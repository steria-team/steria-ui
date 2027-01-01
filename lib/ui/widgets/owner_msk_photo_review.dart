import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:latlong2/latlong.dart' show LatLng;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:steriaf/bloc/account/account.dart';
import 'package:steriaf/bloc/account/msk_photo_review.dart';
import 'package:url_launcher/url_launcher.dart';

/// Mounted only inside the backend-confirmed owner settings. The review
/// endpoint itself must independently authorize the account. No images or
/// decisions are loaded on opening settings.
class OwnerPhotoReviewEntry extends StatefulWidget {
  const OwnerPhotoReviewEntry({super.key, required this.session, this.unavailable});
  final String session;
  final Widget? unavailable;
  @override
  State<OwnerPhotoReviewEntry> createState() => _OwnerPhotoReviewEntryState();
}
class _OwnerPhotoReviewEntryState extends State<OwnerPhotoReviewEntry> {
  PhotoReviewPage? _page;
  bool _loaded = false;
  int _request=0;
  bool _current(String session)=>mounted&&widget.session==session&&context.read<AccountCubit>().state.session==session;
  @override
  void initState(){super.initState();unawaited(_read());}
  @override
  void didUpdateWidget(covariant OwnerPhotoReviewEntry old){super.didUpdateWidget(old);if(old.session!=widget.session){_page=null;_loaded=false;unawaited(_read());}}
  Future<void> _read() async {
    final session=widget.session, request=++_request;
    PhotoReviewPage? page;
    try{page=await PhotoReviewRepository.page(session,limit:1);}catch(_){}
    if(!_current(session)||request!=_request)return;
    setState(() { _page=page; _loaded=true; });
  }
  @override
  Widget build(BuildContext context){
    if(context.watch<AccountCubit>().state.session!=widget.session)return const SizedBox.shrink();
    if(_page==null)return _loaded ? widget.unavailable ?? const SizedBox.shrink() : const SizedBox.shrink();
    final page=_page!, session=widget.session;
    return ListTile(
      key:const ValueKey('owner-photo-review-entry'),contentPadding:EdgeInsets.zero,
      leading:const Icon(Icons.fact_check_outlined),
      title:const Text('Проверка фотографий Москвы'),
      subtitle:Text('Тот ли это дом на снимке? Проверено ${page.accepted+page.rejected+page.unknown} из ${page.total}'),
      trailing:const Icon(Icons.chevron_right),
      onTap:()async{
        if(!_current(session))return;
        final account=context.read<AccountCubit>();
        await Navigator.of(context).push(MaterialPageRoute<void>(builder:(_)=>BlocProvider.value(value:account,child:OwnerPhotoReviewPage(session:session))));
        if(_current(session))await _read();
      },
    );
  }
}

/// One candidate at a time, exact identities and explicit individual actions.
/// An approved photo appears on the card of its building at once.
class OwnerPhotoReviewPage extends StatefulWidget{
  const OwnerPhotoReviewPage({super.key,required this.session});
  final String session;
  @override
  State<OwnerPhotoReviewPage> createState()=>_OwnerPhotoReviewPageState();
}
class _OwnerPhotoReviewPageState extends State<OwnerPhotoReviewPage>{
  static const _limit=20;
  PhotoReviewPage? _page;
  PhotoReviewCandidate? _candidate;
  Uint8List? _preview;
  final _candidateFocus = FocusNode(debugLabel:'photo-review-candidate');
  int _offset=0,_index=0,_request=0;
  String? _pending, _notice;
  bool _loading=true,_busy=false,_failed=false,_authorized=true,_storageReady=false,
      _previewDecoded=false,_previewFailed=false;
  bool get _current=>mounted&&context.read<AccountCubit>().state.session==widget.session;
  @override
  void initState(){super.initState();unawaited(_load(resume:true));}
  @override
  void dispose(){_request++;_preview=null;_candidateFocus.dispose();super.dispose();}

  Future<void> _load({int? offset,int? index,bool resume=false}) async {
    if(!_current)return;
    final request=++_request, session=widget.session;
    final oldCandidateId = _candidate?.id;
    var wantedOffset=offset??_offset,wantedIndex=index??_index;
    setState((){_loading=true;_failed=false;_candidate=null;_preview=null;_previewDecoded=false;_previewFailed=false;});
    PhotoReviewPage? page;
    PhotoReviewCandidate? detail;
    String? pending;
    bool failed=false,storageReady=false,authorized=true;
    try{
      page=await PhotoReviewRepository.page(session,offset:wantedOffset,limit:_limit);
      if(!_current||request!=_request)return;
      // Opened again: continue at the first candidate without a decision.
      if(resume&&page?.firstPending!=null&&page!.firstPending!>0){
        final first=page.firstPending!;
        wantedIndex=first%_limit;
        if(first>=_limit){
          wantedOffset=first-wantedIndex;
          page=await PhotoReviewRepository.page(session,offset:wantedOffset,limit:_limit);
          if(!_current||request!=_request)return;
        }
      }
      authorized=page!=null;
      if(page!=null){
        try{
          final prefs=await SharedPreferences.getInstance();await prefs.reload();
          if(!_current||request!=_request)return;
          final raw=prefs.get(mskPhotoReviewPendingKey);
          pending=raw==null?null:raw is String?raw:'unknown';
          // Resolve only the exact previously admitted decision, never infer
          // completion because a different page or item appeared.
          if(pending!=null&&validPhotoCandidateId(pending)){
            final observed=await PhotoReviewRepository.detail(session,pending);
            if(!_current||request!=_request)return;
            if(observed!=null&&observed.decision!=PhotoReviewDecision.pending){
              if(await prefs.remove(mskPhotoReviewPendingKey))pending=null;
            }
          }
          storageReady=true;
        }catch(_){storageReady=false;}
        if(page.candidates.isNotEmpty){
          final item=page.candidates[wantedIndex.clamp(0,page.candidates.length-1).toInt()];
          detail=await PhotoReviewRepository.detail(session,item.id);
          if(detail==null)authorized=false;
          if(detail!=null&&(detail.buildingId!=item.buildingId||detail.title!=item.title||detail.sourcePage!=item.sourcePage)){
            throw const FormatException('candidate changed');
          }
        }
      }
    }catch(_){failed=true;}
    if(!_current||request!=_request)return;
    setState((){
      _page=authorized?page:null;_candidate=authorized&&!failed?detail:null;
      _offset=wantedOffset;_index=page==null||page.candidates.isEmpty?0:wantedIndex.clamp(0,page.candidates.length-1).toInt();
      _pending=pending;_storageReady=storageReady;_authorized=authorized;_failed=failed;_loading=false;
    });
    if(detail!=null&&authorized&&!failed&&oldCandidateId!=detail.id){
      final id=detail.id;
      WidgetsBinding.instance.addPostFrameCallback((_){
        if(_current&&request==_request&&_candidate?.id==id){_candidateFocus.requestFocus();}
      });
    }
    if(detail!=null&&authorized&&!failed&&detail.previewAllowed){
      await _loadPreview(detail,request);
    }
  }

  // Our server loads the picture from Wikimedia, the app never does.
  Future<void> _loadPreview(PhotoReviewCandidate candidate,int request)async{
    setState(()=>_previewFailed=false);
    Uint8List? bytes;
    try{bytes=await PhotoReviewRepository.preview(widget.session,candidate);}catch(_){}
    if(_current&&request==_request&&_candidate?.id==candidate.id)setState((){_preview=bytes;_previewFailed=bytes==null;});
  }

  bool get _available=>!_loading&&!_busy&&!_failed&&_authorized&&_storageReady&&_pending==null&&
      _page?.enabled==true&&_candidate!=null;
  bool get _canAccept=>_available&&_candidate?.canReviewAccept==true&&_previewDecoded;
  bool get _canReject=>_available&&_candidate!.canReject;
  bool get _canSkip=>_available&&_candidate!.canSkip;
  bool get _hasNext=>_page!=null&&(_index+1<_page!.candidates.length||_page!.nextOffset!=null);
  bool get _hasPrevious=>_index>0||_offset>0;
  Future<void> _next()async{
    if(_page==null)return;
    if(_index+1<_page!.candidates.length){await _load(index:_index+1);}
    else if(_page!.nextOffset case final next?){await _load(offset:next,index:0);}
  }
  Future<void> _previous()async{
    if(_index>0)await _load(index:_index-1);
    else if(_offset>0)await _load(offset:math.max(0,_offset-_limit),index:_limit-1);
  }
  Future<void> _reject()async{
    if(!_canReject)return;
    final id=_candidate!.id;
    final reason=await showDialog<String>(context:context,builder:(dialog)=>SimpleDialog(title:const Text('Почему нет?'),children:[
      for(final entry in photoReviewReasons.entries)SimpleDialogOption(onPressed:()=>Navigator.of(dialog).pop(entry.key),child:Text(entry.value)),
      SimpleDialogOption(onPressed:()=>Navigator.of(dialog).pop(),child:const Text('Отмена')),
    ]));
    if(reason!=null&&_current&&_candidate?.id==id&&_available)await _submit('reject',reason:reason);
  }
  Future<void> _submit(String action,{String? reason})async{
    if(!switch(action){'accept'=>_canAccept,'reject'=>_canReject,_=>_canSkip})return;
    final before=_candidate!,session=widget.session;
    final wanted=switch(action){'accept'=>PhotoReviewDecision.accepted,'reject'=>PhotoReviewDecision.rejected,_=>PhotoReviewDecision.unknown};
    setState((){_busy=true;_notice=null;});
    bool saved=false;
    try{
      final currentQueue = await PhotoReviewRepository.page(session,offset:_offset,limit:_limit);
      if(!_current||currentQueue?.enabled!=true||!currentQueue!.candidates.any((c)=>c.id==before.id&&c.decision==before.decision))return;
      final fresh=await PhotoReviewRepository.detail(session,before.id);
      if(!_current||fresh==null||fresh.decision!=before.decision||!before.sameEvidence(fresh)||
          action=='accept'&&!fresh.canReviewAccept)return;
      final prefs=await SharedPreferences.getInstance();await prefs.reload();
      if(!_current||prefs.get(mskPhotoReviewPendingKey)!=null)return;
      if(!await prefs.setString(mskPhotoReviewPendingKey,before.id)||!_current)return;
      try{await PhotoReviewRepository.decide(session,fresh,action,reason:reason,visual:action=='accept');}catch(_){}
      // Never resubmit a lost response. Read the same exact durable decision.
      if(!_current)return;
      final observed=await PhotoReviewRepository.detail(session,before.id);
      if(!_current)return;
      saved=observed?.decision==wanted;
      if(saved)await prefs.remove(mskPhotoReviewPendingKey);
    }catch(_){}finally{
      if(_current){
        setState(()=>_busy=false);
        if(saved){
          setState(()=>_notice=switch(action){'accept'=>'Фото добавлено в карточку дома.','reject'=>'Фото не будет показано.',_=>'Отложено.'});
          if(_hasNext){await _next();}else{await _load();}
        }else{await _load();}
      }
    }
  }

  String _state(PhotoReviewDecision state)=>switch(state){
    PhotoReviewDecision.pending=>'Ждёт вашего решения',
    PhotoReviewDecision.accepted=>'Вы ответили «Да»: фото показано в карточке',
    PhotoReviewDecision.rejected=>'Вы ответили «Нет»',
    PhotoReviewDecision.unknown=>'Отложено',
  };

  Widget _photo(PhotoReviewCandidate candidate){
    final colors=Theme.of(context).colorScheme;
    final bytes=_preview;
    return AspectRatio(aspectRatio:4/3,child:ClipRRect(borderRadius:BorderRadius.circular(16),child:ColoredBox(color:colors.surfaceContainerHighest,
      child:bytes!=null?InteractiveViewer(child:Image.memory(bytes,key:ValueKey('review-preview-${candidate.id}'),fit:BoxFit.contain,
          semanticLabel:'Снимок, который может показывать дом ${candidate.address}',
          frameBuilder:(context,child,frame,sync){
            if(frame!=null&&!_previewDecoded){final id=candidate.id;WidgetsBinding.instance.addPostFrameCallback((_){if(_current&&_candidate?.id==id&&identical(_preview,bytes))setState(()=>_previewDecoded=true);});}
            return child;
          },errorBuilder:(_,__,___)=>const Center(child:Text('Снимок не удалось отобразить.'))))
        :candidate.previewAllowed&&!_previewFailed?const Center(child:CircularProgressIndicator(semanticsLabel:'Загружаю снимок'))
        :Center(key:const ValueKey('photo-review-no-preview'),child:Padding(padding:const EdgeInsets.all(16),child:Column(mainAxisSize:MainAxisSize.min,children:[
          const Text('Снимок сейчас не загрузился. Без него ответить «Да» нельзя.',textAlign:TextAlign.center),
          if(candidate.previewAllowed)TextButton(key:const ValueKey('photo-review-retry-preview'),onPressed:_busy||_loading?null:()=>_loadPreview(candidate,_request),child:const Text('Загрузить ещё раз')),
        ]))))));
  }

  Widget _section(PhotoReviewCandidate candidate){
    final theme=Theme.of(context),colors=theme.colorScheme;
    return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      Focus(focusNode:_candidateFocus,child:Semantics(header:true,child:Text(candidate.address,style:theme.textTheme.titleLarge))),
      const SizedBox(height:8),
      _photo(candidate),
      const SizedBox(height:12),
      Text('Это этот дом?',style:theme.textTheme.titleMedium),
      const Text('«Да» — фото сразу появится в карточке дома. «Нет», если это другой дом, интерьер, табличка или плохой снимок.'),
      if(candidate.decision!=PhotoReviewDecision.pending)Text(_state(candidate.decision),style:const TextStyle(fontWeight:FontWeight.w600)),
      if(candidate.reason case final reason?)Text(photoReviewReasons[reason]!),
      if(candidate.existing case final existing?)...[
        const SizedBox(height:12),const Text('У дома уже есть фото',style:TextStyle(fontWeight:FontWeight.w600)),
        if(existing.source!=null)Text(existing.source!),
        const Text('Этот экран его не заменяет.'),
      ],
      const SizedBox(height:16),
      Semantics(label:candidate.geometry==null?'Схема: точка дома и точка источника':'Схема: контур дома и точка источника',image:true,
        child:Container(height:150,decoration:BoxDecoration(color:colors.surfaceContainerHighest,borderRadius:BorderRadius.circular(12)),child:CustomPaint(painter:_ReviewGeometryPainter(candidate,colors)))),
      Wrap(spacing:12,children:[Text('● Дом',style:TextStyle(color:colors.primary)),Text('◇ Точка источника',style:TextStyle(color:colors.tertiary))]),
      Text(switch(candidate.priority){
        'exact_filename_address'=>'Почему предложено: адрес дома есть в названии файла.',
        'exact_wlm_address_point'=>'Почему предложено: в списке памятников совпали адрес и точка.',
        'wikidata_monument_point'=>'Почему предложено: снимок памятника из Wikidata, его точка внутри контура дома.',
        _=>'Почему предложено: источник не указал.'}),
      if(candidate.captureDate case final date?)Text('Дата съёмки по источнику: $date'),
      const SizedBox(height:8),
      Text(candidate.title,style:theme.textTheme.bodySmall),
      Wrap(children:[
        TextButton.icon(onPressed:()=>launchUrl(candidate.sourcePage,mode:LaunchMode.externalApplication),icon:const Icon(Icons.open_in_new),label:const Text('Страница снимка')),
        if(candidate.pointerRevision case final revision?)TextButton(onPressed:()=>launchUrl(revision,mode:LaunchMode.externalApplication),child:const Text('Запись о памятнике')),
      ]),
    ]);
  }

  @override
  Widget build(BuildContext context){
    final authorized=context.watch<AccountCubit>().state.session==widget.session&&_authorized;
    final page=authorized?_page:null,candidate=authorized?_candidate:null;
    return Scaffold(appBar:AppBar(title:const Text('Проверка фотографий')),
      body:SafeArea(child:Center(child:ConstrainedBox(constraints:const BoxConstraints(maxWidth:680),child:Column(children:[
        if(!authorized)const Expanded(child:Center(child:Text('Доступ закрыт.')))
        else ...[
          Padding(padding:const EdgeInsets.fromLTRB(16,8,16,4),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
            if(page!=null)Text('Проверено ${page.accepted+page.rejected+page.unknown} из ${page.total}'),
            if(page!=null)Text('Да: ${page.accepted} · Нет: ${page.rejected} · Отложено: ${page.unknown}'),
            if(page!=null&&!page.enabled)const Text('Проверка выключена. Доступно только чтение.'),
            if(_pending!=null)const Text('Не знаю, записался ли прошлый ответ. Нажмите «Проверить состояние».'),
            if(page!=null&&!_storageReady)const Text('Не удалось прочитать память приложения, ответы пока недоступны.'),
            if(_notice case final notice?)Semantics(key:const ValueKey('photo-review-notice'),liveRegion:true,child:Text(notice)),
            if(_loading||_busy)const LinearProgressIndicator(semanticsLabel:'Читаю очередь проверки'),
          ])),
          Expanded(child:SingleChildScrollView(key:ValueKey(candidate?.id??'empty-review'),padding:const EdgeInsets.all(16),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
            if(_failed)const Text('Не удалось прочитать очередь. Проверьте состояние.'),
            if(candidate!=null)_section(candidate)
            else if(!_loading&&!_failed)const Text('Нет кандидата для просмотра.'),
          ]))),
          Padding(padding:const EdgeInsets.fromLTRB(8,4,8,8),child:Column(children:[
            if(page!=null)Row(mainAxisAlignment:MainAxisAlignment.spaceBetween,children:[
              IconButton(tooltip:'Предыдущий кандидат',onPressed:!_busy&&!_loading&&_hasPrevious?_previous:null,icon:const Icon(Icons.chevron_left)),
              Flexible(child:Text(page.total==0?'Нет кандидатов':'${_offset+_index+1} из ${page.total}',textAlign:TextAlign.center)),
              IconButton(tooltip:'Следующий кандидат',onPressed:!_busy&&!_loading&&_hasNext?_next:null,icon:const Icon(Icons.chevron_right)),
            ]),
            Wrap(alignment:WrapAlignment.center,spacing:8,runSpacing:6,children:[
              FilledButton(key:const ValueKey('photo-review-accept'),onPressed:_canAccept?()=>_submit('accept'):null,child:const Text('Да')),
              OutlinedButton(key:const ValueKey('photo-review-reject'),onPressed:_canReject?_reject:null,child:const Text('Нет')),
              OutlinedButton(key:const ValueKey('photo-review-skip'),onPressed:_canSkip?()=>_submit('skip'):null,child:const Text('Пропустить')),
              if(_pending!=null||_failed||page!=null&&!_storageReady)TextButton(key:const ValueKey('photo-review-refresh'),onPressed:!_busy&&!_loading?_load:null,child:const Text('Проверить состояние')),
            ]),
          ])),
        ],
      ])))));
  }
}

/// A local schematic of the exact supplied geometry and two coordinates.
/// This is not a map tile, address guess or photo-location verification.
class _ReviewGeometryPainter extends CustomPainter{
  const _ReviewGeometryPainter(this.candidate,this.colors);
  final PhotoReviewCandidate candidate;
  final ColorScheme colors;
  @override
  void paint(Canvas canvas,Size size){
    final points=[candidate.buildingPoint,candidate.sourcePoint,...?candidate.geometry?.rings.expand((p)=>p).expand((r)=>r)];
    final center=candidate.buildingPoint,cos=math.cos(center.latitude*math.pi/180).abs().clamp(.01,1.0).toDouble();
    Offset meters(LatLng point)=>Offset((point.longitude-center.longitude)*cos,(center.latitude-point.latitude));
    final offsets=points.map(meters).toList();
    var minX=offsets.map((p)=>p.dx).reduce(math.min),maxX=offsets.map((p)=>p.dx).reduce(math.max),minY=offsets.map((p)=>p.dy).reduce(math.min),maxY=offsets.map((p)=>p.dy).reduce(math.max);
    if(maxX-minX<.00004){final mid=(minX+maxX)/2;minX=mid-.00002;maxX=mid+.00002;}
    if(maxY-minY<.00004){final mid=(minY+maxY)/2;minY=mid-.00002;maxY=mid+.00002;}
    final scale=math.min((size.width-36)/(maxX-minX),(size.height-36)/(maxY-minY));
    Offset project(LatLng point){final p=meters(point);return Offset(size.width/2+(p.dx-(minX+maxX)/2)*scale,size.height/2+(p.dy-(minY+maxY)/2)*scale);}
    if(candidate.geometry case final geometry?){
      final path=Path()..fillType=PathFillType.evenOdd;
      for(final part in geometry.rings){for(final ring in part){path.addPolygon(ring.map(project).toList(),true);}}
      canvas.drawPath(path,Paint()..color=colors.primary.withValues(alpha:.18));
      canvas.drawPath(path,Paint()..color=colors.primary..style=PaintingStyle.stroke..strokeWidth=2);
    }
    final house=project(candidate.buildingPoint),source=project(candidate.sourcePoint);
    canvas.drawLine(house,source,Paint()..color=colors.outline..strokeWidth=1);
    canvas.drawCircle(house,6,Paint()..color=colors.primary);
    canvas.drawPath(Path()..moveTo(source.dx,source.dy-8)..lineTo(source.dx+8,source.dy)..lineTo(source.dx,source.dy+8)..lineTo(source.dx-8,source.dy)..close(),Paint()..color=colors.tertiary..style=PaintingStyle.stroke..strokeWidth=3);
  }
  @override
  bool shouldRepaint(covariant _ReviewGeometryPainter old)=>old.candidate!=candidate||old.colors!=colors;
}
