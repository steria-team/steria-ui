import 'dart:convert';
import 'dart:typed_data';

import 'package:steriaf/api/owner_http.dart' as http;
import 'package:latlong2/latlong.dart';
import 'package:steriaf/bloc/house/house_repository.dart';
import 'package:steriaf/bloc/map/city_features.dart';

const mskPhotoReviewPendingKey = 'owner.mskPhotoReview.pendingV1';
const photoReviewPath = '/v1/admin/msk-photo-review';
const photoReviewReasons = <String, String>{
  'wrong_building': 'Другой дом',
  'poor_quality': 'Плохой снимок или не фасад',
  'unclear_identity': 'Непонятно, какой это дом',
  'duplicate': 'Дубликат',
  'other': 'Другая причина',
};

bool validPhotoCandidateId(Object? value) => value is String && RegExp(r'^[0-9a-f]{32}$').hasMatch(value);
String? _text(Object? raw, int limit) => raw is String && raw.trim().isNotEmpty &&
    raw.length <= limit && !RegExp(r'[\x00-\x1F\x7F]').hasMatch(raw) ? raw.trim() : null;
String _requiredText(Object? raw, int limit) => _text(raw, limit) ?? (throw const FormatException('invalid review text'));
int _count(Object? raw) => raw is int && raw >= 0 && raw <= 1000000 ? raw : (throw const FormatException('invalid review count'));
LatLng? _point(Object? raw) {
  if (raw is! Map || raw['lat'] is! num || raw['lon'] is! num) return null;
  final lat = (raw['lat'] as num).toDouble(), lon = (raw['lon'] as num).toDouble();
  return lat.isFinite && lon.isFinite && lat.abs() <= 90 && lon.abs() <= 180 ? LatLng(lat,lon) : null;
}
Uri? _commonsPage(Object? raw, String title) {
  if (_text(raw, 1000) == null) return null;
  final uri = Uri.tryParse(raw as String);
  if (uri == null || uri.scheme != 'https' || uri.host != 'commons.wikimedia.org' ||
      uri.userInfo.isNotEmpty || uri.hasPort || uri.hasQuery || uri.hasFragment ||
      uri.pathSegments.length != 2 || uri.pathSegments.first != 'wiki' ||
      uri.pathSegments.last.replaceAll('_',' ') != title.replaceAll('_',' ')) return null;
  return uri;
}

/// The record which proposed the picture: a Wikivoyage list or a Wikidata item.
Uri? _pointerRevision(Object? raw) {
  final uri = Uri.tryParse(_text(raw, 200) ?? '');
  if (uri == null || uri.scheme != 'https' || uri.userInfo.isNotEmpty || uri.hasPort || uri.hasFragment) return null;
  final known = switch (uri.host) {
    'ru.wikivoyage.org' => !uri.hasQuery && RegExp(r'^/wiki/Special:PermanentLink/[1-9][0-9]*$').hasMatch(uri.path),
    'www.wikidata.org' => !uri.hasQuery && RegExp(r'^/wiki/Q[1-9][0-9]*$').hasMatch(uri.path),
    _ => false,
  };
  return known ? uri : null;
}

class PhotoReviewExisting {
  const PhotoReviewExisting(this.source, this.license, this.creator, this.date);
  final String? source, license, creator, date;
  static PhotoReviewExisting? tryParse(Object? raw) {
    if (raw is! Map) return null;
    // No image URL is loaded by the review UI. Existing published photo is
    // preserved, not silently replaced by an approval.
    final source = Uri.tryParse(_text(raw['source'], 800) ?? '');
    final title = source != null && source.scheme == 'https' && source.host == 'commons.wikimedia.org' &&
        source.userInfo.isEmpty && !source.hasPort && !source.hasQuery && !source.hasFragment &&
        source.pathSegments.length == 2 && source.pathSegments.first == 'wiki' && source.pathSegments.last.startsWith('File:')
        ? source.pathSegments.last.replaceAll('_', ' ') : null;
    return PhotoReviewExisting(title, _text(raw['license'], 100),
      _text(raw['creator'], 240), _text(raw['capture_date'], 100));
  }
}

enum PhotoReviewDecision { pending, accepted, rejected, unknown }

class PhotoReviewCandidate {
  const PhotoReviewCandidate._({required this.id, required this.buildingId,
    required this.address, required this.title, required this.sourcePage,
    required this.buildingPoint, required this.sourcePoint, required this.identity,
    required this.previewAllowed,
    required this.geometryVerified, required this.geometry, required this.decision,
    required this.reason, required this.existing, required this.captureDate, required this.priority, required this.pointerRevision});
  final String id, buildingId, address, title, identity, priority;
  final Uri sourcePage;
  final Uri? pointerRevision;
  final LatLng buildingPoint, sourcePoint;
  final bool previewAllowed, geometryVerified;
  final CityFeature? geometry;
  final PhotoReviewDecision decision;
  final String? reason, captureDate;
  final PhotoReviewExisting? existing;
  /// A postponed candidate can be decided later, an approved one withdrawn;
  /// a rejection is final.
  bool get canReject => decision != PhotoReviewDecision.rejected;
  bool get canSkip => decision == PhotoReviewDecision.pending;
  bool get canReviewAccept => (decision == PhotoReviewDecision.pending || decision == PhotoReviewDecision.unknown) &&
      identity == 'exact_unique' && geometryVerified && previewAllowed && existing == null;

  static PhotoReviewCandidate parse(Object? raw) {
    if (raw is! Map || !validPhotoCandidateId(raw['candidate_id']) || raw['city'] != 'msk' ||
        raw['building_id'] is! String || !RegExp(r'^msk-osm-(way|relation)-[1-9][0-9]*$').hasMatch(raw['building_id']) ||
        !['exact_unique','ambiguous','outside','unknown'].contains(raw['identity_state']) ||
        raw['preview_allowed'] is! bool) {
      throw const FormatException('invalid photo review candidate');
    }
    final id = raw['candidate_id'] as String, buildingId = raw['building_id'] as String;
    final address = _requiredText(raw['address'], 300), title = _requiredText(raw['source_title'], 300);
    final sourcePage = title.startsWith('File:') ? _commonsPage(raw['source_page'], title) : null;
    final buildingPoint = _point(raw['building_point']), sourcePoint = _point(raw['source_point']);
    if (sourcePage == null || buildingPoint == null || sourcePoint == null) throw const FormatException('invalid candidate identity');
    final decision = PhotoReviewDecision.values.asNameMap()[raw['decision']];
    if (decision == null) throw const FormatException('invalid review decision');
    final previewPath = '$photoReviewPath/$id/preview';
    final previewAllowed = raw['preview_allowed'] == true && raw['preview_url'] == previewPath;
    final geometryVerified = raw['geometry_verified'] == true;
    CityFeature? geometry;
    // Optional bounded geometry from the exact owner candidate detail, never
    // guessed from a neighbor or fetched from another source.
    if (geometryVerified && raw['building_geometry'] is Map) {
      try {
        final shape = raw['building_geometry'] as Map;
        if (['Polygon','MultiPolygon'].contains(shape['type']) && json.encode(shape).length <= 65536) {
          final parsed = CityFeature.fromJson({'id':buildingId,'geometry':shape,'properties':{'address':address}});
          final rings=parsed.rings.expand((part)=>part);
          final points=rings.expand((ring)=>ring);
          if (parsed.rings.isNotEmpty && points.length <= 4096 && rings.every((ring)=>ring.first==ring.last) &&
              points.every((p)=>(p.latitude-buildingPoint.latitude).abs()<.02 && (p.longitude-buildingPoint.longitude).abs()<.02)) geometry = parsed;
        }
      } catch (_) { geometry = null; }
    }
    return PhotoReviewCandidate._(id:id,buildingId:buildingId,address:address,title:title,sourcePage:sourcePage,
      buildingPoint:buildingPoint,sourcePoint:sourcePoint,identity:raw['identity_state'] as String,
      previewAllowed:previewAllowed,
      geometryVerified:geometryVerified,geometry:geometry,decision:decision,
      reason:photoReviewReasons.containsKey(raw['reason']) ? raw['reason'] as String : null,
      existing:PhotoReviewExisting.tryParse(raw['existing_photo']),
      captureDate:_text(raw['capture_date'],100),
      priority:['exact_filename_address','exact_wlm_address_point','wikidata_monument_point'].contains(raw['priority']) ? raw['priority'] as String : 'unknown',
      pointerRevision:_pointerRevision(raw['source_revision_url']));
  }

  bool sameEvidence(PhotoReviewCandidate other) => id == other.id && buildingId == other.buildingId &&
      address == other.address && title == other.title && sourcePage == other.sourcePage && pointerRevision == other.pointerRevision &&
      buildingPoint == other.buildingPoint && sourcePoint == other.sourcePoint &&
      identity == other.identity && geometryVerified == other.geometryVerified &&
      previewAllowed == other.previewAllowed &&
      captureDate == other.captureDate && (existing == null) == (other.existing == null);
}

class PhotoReviewPage {
  const PhotoReviewPage._(this.enabled,this.total,this.pending,this.accepted,this.rejected,this.unknown,this.offset,this.nextOffset,this.firstPending,this.candidates,this.categoryOnlyCount);
  final bool enabled;
  final int total,pending,accepted,rejected,unknown,offset;
  final int? nextOffset, categoryOnlyCount;
  /// Where the review continues; null if all are decided or the server is old.
  final int? firstPending;
  final List<PhotoReviewCandidate> candidates;
  static PhotoReviewPage parse(Object? raw, int requestedOffset, int limit) {
    if (raw is! Map || raw['version'] != 1 || raw['enabled'] is! bool || raw['offset'] != requestedOffset || raw['candidates'] is! List) throw const FormatException('invalid review page');
    final total = _count(raw['total']), pending = _count(raw['pending']), accepted = _count(raw['accepted']), rejected = _count(raw['rejected']), unknown = _count(raw['unknown']);
    final candidates = (raw['candidates'] as List).map(PhotoReviewCandidate.parse).toList();
    final next = raw['next_offset'];
    if (pending+accepted+rejected+unknown != total || candidates.length > limit || requestedOffset+candidates.length > total ||
        candidates.map((c)=>c.id).toSet().length != candidates.length ||
        (next != null && (next is! int || next != requestedOffset+candidates.length || next <= requestedOffset || next >= total))) throw const FormatException('invalid review progress');
    return PhotoReviewPage._(raw['enabled'] as bool,total,pending,accepted,rejected,unknown,requestedOffset,next as int?,raw['first_pending'] is int && raw['first_pending'] >= 0 && raw['first_pending'] < total ? raw['first_pending'] as int : null,List.unmodifiable(candidates),raw['category_only_count'] == null ? null : _count(raw['category_only_count']));
  }
}

class PhotoReviewRepository {
  static Uri _uri([String suffix = '']) => Uri.parse(HouseRepository.baseUrl).resolve('$photoReviewPath$suffix');
  static Map<String,String> _headers(String session) => {'Authorization':'Bearer $session'};
  static Future<PhotoReviewPage?> page(String session,{int offset=0,int limit=20}) async {
    if(session.isEmpty||offset<0||limit<1||limit>20) return null;
    final response=await http.get(_uri().replace(queryParameters:{'offset':'$offset','limit':'$limit'}),headers:_headers(session)).timeout(const Duration(seconds:10));
    if([401,403,404].contains(response.statusCode)) return null;
    if(response.statusCode!=200) throw const FormatException('review queue unavailable');
    return PhotoReviewPage.parse(json.decode(utf8.decode(response.bodyBytes)),offset,limit);
  }
  static Future<PhotoReviewCandidate?> detail(String session,String id) async {
    if(session.isEmpty||!validPhotoCandidateId(id)) return null;
    final response=await http.get(_uri('/$id'),headers:_headers(session)).timeout(const Duration(seconds:10));
    if([401,403,404].contains(response.statusCode)) return null;
    if(response.statusCode!=200) throw const FormatException('review item unavailable');
    final candidate=PhotoReviewCandidate.parse(json.decode(utf8.decode(response.bodyBytes)));
    if(candidate.id!=id) throw const FormatException('wrong review candidate');
    return candidate;
  }
  // Called only from the opened review page. The server loads the picture;
  // no raw Commons URL or redirect is used.
  static Future<Uint8List?> preview(String session,PhotoReviewCandidate candidate) async {
    if(session.isEmpty||!candidate.previewAllowed) return null;
    final client=http.Client();
    try {
      final req=http.Request('GET',_uri('/${candidate.id}/preview'))..followRedirects=false..headers.addAll(_headers(session));
      final response=await client.send(req).timeout(const Duration(seconds:30));
      final mime=response.headers['content-type']?.split(';').first.trim();
      const cap=5*1024*1024;
      if(response.statusCode!=200||!['image/jpeg','image/png','image/webp'].contains(mime)|| (response.contentLength??0)>cap) return null;
      final bytes=BytesBuilder(copy:false);
      await for(final chunk in response.stream.timeout(const Duration(seconds:10))) {
        if(bytes.length+chunk.length>cap) return null;
        bytes.add(chunk);
      }
      final b=bytes.takeBytes();
      final jpeg=b.length>=3&&b[0]==0xff&&b[1]==0xd8&&b[2]==0xff;
      final png=b.length>=8&&b[0]==0x89&&b[1]==0x50&&b[2]==0x4e&&b[3]==0x47;
      final webp=b.length>=12&&ascii.decode(b.sublist(0,4),allowInvalid:true)=='RIFF'&&ascii.decode(b.sublist(8,12),allowInvalid:true)=='WEBP';
      return (mime=='image/jpeg'&&jpeg||mime=='image/png'&&png||mime=='image/webp'&&webp)?b:null;
    } finally {client.close();}
  }
  static Future<void> decide(String session,PhotoReviewCandidate candidate,String decision,{String? reason,bool visual=false}) async {
    if(session.isEmpty||!['accept','reject','skip'].contains(decision)||(decision=='skip'&&!candidate.canSkip)||
      (decision=='reject'&&(!candidate.canReject||!photoReviewReasons.containsKey(reason)))||(decision=='accept'&&(!candidate.canReviewAccept||!visual))) throw const FormatException('invalid review action');
    await http.post(_uri('/${candidate.id}/decision'),headers:{..._headers(session),'Content-Type':'application/json','X-Steria-Intent':'explicit-review'},body:json.encode({
      'decision':decision,'confirm':true,if(decision=='reject') 'reason':reason,
      if(decision=='accept') 'visual_confirmed':true,
    })).timeout(const Duration(seconds:40));
  }
}
