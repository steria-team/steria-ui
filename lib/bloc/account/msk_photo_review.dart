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
  'unclear_identity': 'Не удалось установить точное здание',
  'license_unverified': 'Права не подтверждены',
  'poor_quality': 'Фото не подходит по качеству',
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

Uri? _pointerRevision(Object? raw) {
  if (_text(raw, 200) == null) return null;
  final uri = Uri.tryParse(raw as String);
  if (uri == null || uri.scheme != 'https' || uri.host != 'ru.wikivoyage.org' ||
      uri.userInfo.isNotEmpty || uri.hasPort || uri.hasQuery || uri.hasFragment ||
      !RegExp(r'^/wiki/Special:PermanentLink/[1-9][0-9]*$').hasMatch(uri.path)) return null;
  return uri;
}

class PhotoReviewLicense {
  const PhotoReviewLicense._(this.name, this.url, this.creator, this.captureDate, this.checkedAt);
  final String name, creator;
  final Uri url;
  final String? captureDate;
  final DateTime checkedAt;

  // Client fails closed for display; the backend must independently validate
  // file-level rights and the exact reviewed cached image before approval.
  static PhotoReviewLicense? tryParse(Object? raw) {
    if (raw is! Map) return null;
    final name = _text(raw['name'], 80), creator = _text(raw['creator'], 240);
    final source = _text(raw['url'], 300), checked = raw['checked_at'];
    if (name == null || creator == null || source == null || checked is! String || DateTime.tryParse(checked) == null) return null;
    final uri = Uri.tryParse(source);
    if (uri == null || uri.scheme != 'https' || !['creativecommons.org','www.creativecommons.org'].contains(uri.host) ||
        uri.userInfo.isNotEmpty || uri.hasPort || uri.hasQuery || uri.hasFragment) return null;
    final path = uri.path.replaceFirst(RegExp(r'/$'), '');
    final allowed = RegExp(r'^/licenses/(by|by-sa)/(2\.0|2\.5|3\.0|4\.0)$').hasMatch(path) ||
        path == '/publicdomain/zero/1.0' || path == '/publicdomain/mark/1.0';
    if (!allowed) return null;
    final match = RegExp(r'^/licenses/(by|by-sa)/(2\.0|2\.5|3\.0|4\.0)$').firstMatch(path);
    final normalized = name.toUpperCase();
    final nameMatches = match != null
        ? normalized == 'CC ${match.group(1)!.toUpperCase()} ${match.group(2)}'
        : path == '/publicdomain/zero/1.0' ? normalized == 'CC0 1.0' : normalized == 'PUBLIC DOMAIN';
    if (!nameMatches) return null;
    return PhotoReviewLicense._(name, uri, creator, _text(raw['capture_date'], 100), DateTime.parse(checked));
  }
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
    required this.licenseState, required this.license, required this.previewAllowed,
    required this.geometryVerified, required this.geometry, required this.decision,
    required this.reason, required this.existing, required this.captureDate, required this.priority, required this.pointerRevision, required this.pointerLicenseKnown});
  final String id, buildingId, address, title, identity, licenseState, priority;
  final Uri sourcePage;
  final Uri? pointerRevision;
  final bool pointerLicenseKnown;
  final LatLng buildingPoint, sourcePoint;
  final PhotoReviewLicense? license;
  final bool previewAllowed, geometryVerified;
  final CityFeature? geometry;
  final PhotoReviewDecision decision;
  final String? reason, captureDate;
  final PhotoReviewExisting? existing;
  bool get canReviewAccept => decision == PhotoReviewDecision.pending &&
      identity == 'exact_unique' && geometryVerified && previewAllowed && license != null && existing == null;

  static PhotoReviewCandidate parse(Object? raw) {
    if (raw is! Map || !validPhotoCandidateId(raw['candidate_id']) || raw['city'] != 'msk' ||
        raw['building_id'] is! String || !RegExp(r'^msk-osm-(way|relation)-[1-9][0-9]*$').hasMatch(raw['building_id']) ||
        !['exact_unique','ambiguous','outside','unknown'].contains(raw['identity_state']) ||
        !['unverified','verified','blocked'].contains(raw['license_state']) || raw['preview_allowed'] is! bool) {
      throw const FormatException('invalid photo review candidate');
    }
    final id = raw['candidate_id'] as String, buildingId = raw['building_id'] as String;
    final address = _requiredText(raw['address'], 300), title = _requiredText(raw['source_title'], 300);
    final sourcePage = title.startsWith('File:') ? _commonsPage(raw['source_page'], title) : null;
    final buildingPoint = _point(raw['building_point']), sourcePoint = _point(raw['source_point']);
    if (sourcePage == null || buildingPoint == null || sourcePoint == null) throw const FormatException('invalid candidate identity');
    final decision = PhotoReviewDecision.values.asNameMap()[raw['decision']];
    if (decision == null) throw const FormatException('invalid review decision');
    final license = raw['license_state'] == 'verified' ? PhotoReviewLicense.tryParse(raw['license']) : null;
    final previewPath = '$photoReviewPath/$id/preview';
    final previewAllowed = raw['preview_allowed'] == true && license != null &&
        raw['preview_url'] == previewPath;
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
      licenseState:raw['license_state'] as String,license:license,previewAllowed:previewAllowed,
      geometryVerified:geometryVerified,geometry:geometry,decision:decision,
      reason:photoReviewReasons.containsKey(raw['reason']) ? raw['reason'] as String : null,
      existing:PhotoReviewExisting.tryParse(raw['existing_photo']),
      captureDate:license?.captureDate ?? _text(raw['capture_date'],100),
      priority:['exact_filename_address','exact_wlm_address_point'].contains(raw['priority']) ? raw['priority'] as String : 'unknown',
      pointerRevision:_pointerRevision(raw['source_revision_url']),
      pointerLicenseKnown:raw['source_attribution_license']=='CC BY-SA 4.0');
  }

  bool sameEvidence(PhotoReviewCandidate other) => id == other.id && buildingId == other.buildingId &&
      address == other.address && title == other.title && sourcePage == other.sourcePage && pointerRevision == other.pointerRevision && pointerLicenseKnown == other.pointerLicenseKnown &&
      buildingPoint == other.buildingPoint && sourcePoint == other.sourcePoint &&
      identity == other.identity && geometryVerified == other.geometryVerified &&
      licenseState == other.licenseState && previewAllowed == other.previewAllowed &&
      license?.name == other.license?.name && license?.creator == other.license?.creator && license?.url == other.license?.url && license?.checkedAt == other.license?.checkedAt &&
      captureDate == other.captureDate && (existing == null) == (other.existing == null);
}

class PhotoReviewPage {
  const PhotoReviewPage._(this.enabled,this.total,this.pending,this.accepted,this.rejected,this.unknown,this.offset,this.nextOffset,this.candidates,this.categoryOnlyCount);
  final bool enabled;
  final int total,pending,accepted,rejected,unknown,offset;
  final int? nextOffset, categoryOnlyCount;
  final List<PhotoReviewCandidate> candidates;
  static PhotoReviewPage parse(Object? raw, int requestedOffset, int limit) {
    if (raw is! Map || raw['version'] != 1 || raw['enabled'] is! bool || raw['offset'] != requestedOffset || raw['candidates'] is! List) throw const FormatException('invalid review page');
    final total = _count(raw['total']), pending = _count(raw['pending']), accepted = _count(raw['accepted']), rejected = _count(raw['rejected']), unknown = _count(raw['unknown']);
    final candidates = (raw['candidates'] as List).map(PhotoReviewCandidate.parse).toList();
    final next = raw['next_offset'];
    if (pending+accepted+rejected+unknown != total || candidates.length > limit || requestedOffset+candidates.length > total ||
        candidates.map((c)=>c.id).toSet().length != candidates.length ||
        (next != null && (next is! int || next != requestedOffset+candidates.length || next <= requestedOffset || next >= total))) throw const FormatException('invalid review progress');
    return PhotoReviewPage._(raw['enabled'] as bool,total,pending,accepted,rejected,unknown,requestedOffset,next as int?,List.unmodifiable(candidates),raw['category_only_count'] == null ? null : _count(raw['category_only_count']));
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
  // Only explicitly opened review page may call this with fresh verified
  // metadata; no raw Commons URL, redirect or ordinary photo fetch is used.
  static Future<Uint8List?> preview(String session,PhotoReviewCandidate candidate) async {
    if(session.isEmpty||!candidate.previewAllowed||candidate.license==null) return null;
    final client=http.Client();
    try {
      final req=http.Request('GET',_uri('/${candidate.id}/preview'))..followRedirects=false..headers.addAll(_headers(session));
      final response=await client.send(req).timeout(const Duration(seconds:10));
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
  static Future<void> decide(String session,PhotoReviewCandidate candidate,String decision,{String? reason,bool visual=false,bool rights=false}) async {
    if(session.isEmpty||candidate.decision!=PhotoReviewDecision.pending||!['accept','reject','skip'].contains(decision)||
      (decision=='reject'&&!photoReviewReasons.containsKey(reason))||(decision=='accept'&&(!candidate.canReviewAccept||!visual||!rights))) throw const FormatException('invalid review action');
    await http.post(_uri('/${candidate.id}/decision'),headers:{..._headers(session),'Content-Type':'application/json','X-Steria-Intent':'explicit-review'},body:json.encode({
      'decision':decision,'confirm':true,if(decision=='reject') 'reason':reason,
      if(decision=='accept') 'visual_confirmed':true,if(decision=='accept') 'rights_confirmed':true,
    })).timeout(const Duration(seconds:15));
  }
}
