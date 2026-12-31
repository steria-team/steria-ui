import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:steriaf/bloc/account/research_job_diagnostics.dart';

const job = '0123456789abcdef0123456789abcdef';

Map<String, dynamic> trace() => {
  'job_id': job,
  'status': 'not_found',
  'day': '2026-12-31',
  'job_reserved_milli_rub': 3000,
  'calls': [{'operation': 'web_search'}],
  'diagnostics': {
    'search_queries': 0,
    'candidate_results': 3,
    'read_failed': 1,
    'read_reasons': {'page_content': 1, 'raw_url': 'https://private.example/path'},
    'extracted_claims': -1,
    'query': 'do not render private query',
    'hosts': [
      {'host': 'example.org', 'results': 3, 'no_exact_evidence': 2, 'read_failed': 1, 'read_reasons': {'page_content': 1}},
      {'host': 'https://unsafe.example/path', 'results': 1},
    ],
  },
};

void main() {
  test('trace accepts only the requested job and known safe counters', () {
    final result = ResearchJobDiagnostics.parse(trace(), job);
    expect(result.counters, {'search_queries': 0, 'candidate_results': 3, 'read_failed': 1});
    expect(result.hosts.single.hostname, 'example.org');
    expect(result.hosts.single.counters['no_exact_evidence'], 2);
    expect(result.readReasons, {'page_content': 1});
    expect(result.hosts.single.readReasons, {'page_content': 1});
    expect(result.calls, 1);
    expect(result.reserved, 3000);
    expect(() => ResearchJobDiagnostics.parse(trace(), '00000000000000000000000000000000'),
        throwsFormatException);
    final old = trace()..remove('diagnostics');
    expect(ResearchJobDiagnostics.parse(old, job).counters, isNull);
  });

  test('optional reason counts are bounded and never inflate the denial/read-failure subtotal', () {
    final missing = trace();
    (missing['diagnostics'] as Map).remove('read_reasons');
    expect(ResearchJobDiagnostics.parse(missing, job).readReasons, isEmpty);
    for (final invalid in [
      {'page_content': 2}, {'page_content': 6}, {'page_content': -1},
      {'page_content': 0}, {'page_content': 1, 'robots_fetch': 1},
    ]) {
      final data = trace();
      (data['diagnostics'] as Map)['read_reasons'] = invalid;
      expect(ResearchJobDiagnostics.parse(data, job).readReasons, isEmpty);
    }
  });

  test('explicit owner job trace is GET only, denial cannot expose trace', () async {
    final requests = <http.Request>[];
    await http.runWithClient(() async {
      final result = await ResearchJobDiagnostics.fetch(session: 'owner', jobId: job);
      expect(result?.jobId, job);
      expect(await ResearchJobDiagnostics.fetch(session: 'visitor', jobId: job), isNull);
      await expectLater(ResearchJobDiagnostics.fetch(session: 'owner', jobId: '../bad'),
          throwsFormatException);
    }, () => MockClient((request) async {
      requests.add(request);
      expect(request.method, 'GET');
      expect(request.url.path, '/v1/admin/building-research/jobs/$job');
      final owner = request.headers['Authorization'] == 'Bearer owner' ||
          request.headers['authorization'] == 'Bearer owner';
      return http.Response.bytes(utf8.encode(json.encode(trace())), owner ? 200 : 403);
    }));
    expect(requests, hasLength(2));
  });
}
