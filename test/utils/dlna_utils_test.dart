import 'package:PiliPlus/models/common/video/base_quality.dart';
import 'package:PiliPlus/models_new/live/live_room_play_info/codec.dart';
import 'package:PiliPlus/models_new/live/live_room_play_info/format.dart';
import 'package:PiliPlus/models_new/live/live_room_play_info/stream.dart';
import 'package:PiliPlus/models_new/live/live_room_play_info/url_info.dart';
import 'package:PiliPlus/utils/dlna_utils.dart';
import 'package:dlna_dart/dlna.dart';
import 'package:dlna_dart/xmlParser.dart' show DeviceInfo, VideoMime;
import 'package:flutter_test/flutter_test.dart';

CodecItem codec(String name, {String baseUrl = '/live/index.m3u8'}) =>
    CodecItem(
      codecName: name,
      currentQn: LiveQuality.bluRay,
      acceptQn: const [LiveQuality.bluRay],
      baseUrl: baseUrl,
      urlInfo: [UrlInfo(host: 'https://live.example.com', extra: '?token=1')],
    );

DLNADevice deviceWithControlUrl(String path) => DLNADevice(
  DeviceInfo(
    'http://192.0.2.1:49152',
    'urn:schemas-upnp-org:device:MediaRenderer:1',
    'Test TV',
    [
      {
        'serviceType': 'urn:schemas-upnp-org:service:AVTransport:1',
        'serviceId': 'urn:upnp-org:serviceId:AVTransport',
        'controlURL': path,
      },
    ],
  ),
);

void main() {
  test('legacy Lebo control URL resolves before sending a cast request', () {
    final device = deviceWithControlUrl(
      '_urn:schemas-upnp-org:service:AVTransport_control',
    );
    expect(() => device.controlURL('AVTransport'), throwsFormatException);

    normalizeLegacyDlnaControlUrls(device);

    expect(
      device.controlURL('AVTransport'),
      'http://192.0.2.1:49152/_urn:schemas-upnp-org:service:AVTransport_control',
    );
    normalizeLegacyDlnaControlUrls(device);
    expect(
      device.info.serviceList.single['controlURL'],
      './_urn:schemas-upnp-org:service:AVTransport_control',
    );
  });

  test('standard control URLs retain their original resolution', () {
    for (final path in [
      '/upnp/control/AVTransport',
      'upnp/control/AVTransport',
      'http://192.0.2.2:1234/control',
      'https://example.com/control',
    ]) {
      final device = deviceWithControlUrl(path);
      final original = device.controlURL('AVTransport');
      normalizeLegacyDlnaControlUrls(device);
      expect(device.info.serviceList.single['controlURL'], path);
      expect(device.controlURL('AVTransport'), original);
    }
  });

  test('all legacy services use the port advertised by the receiver', () {
    final device = DLNADevice(
      DeviceInfo(
        'http://192.0.2.1:54321',
        'urn:schemas-upnp-org:device:MediaRenderer:1',
        'Test TV',
        [
          for (final service in ['AVTransport', 'RenderingControl'])
            {
              'serviceType': 'urn:schemas-upnp-org:service:$service:1',
              'serviceId': 'urn:upnp-org:serviceId:$service',
              'controlURL': '_urn:schemas-upnp-org:service:${service}_control',
            },
        ],
      ),
    );
    normalizeLegacyDlnaControlUrls(device);
    for (final service in ['AVTransport', 'RenderingControl']) {
      expect(
        device.controlURL(service),
        'http://192.0.2.1:54321/_urn:schemas-upnp-org:service:${service}_control',
      );
    }
  });

  test('DIDL metadata stays escaped inside the SOAP text argument', () {
    final soap = XmlText.setPlayURLXml(
      'https://example.com/video.mp4?a=1&b=2',
      title: 'Test & TV',
      type: VideoMime.mp4,
    );
    expect(soap, contains('<CurrentURIMetaData>&lt;DIDL-Lite'));
    expect(soap, isNot(contains('<CurrentURIMetaData><DIDL-Lite')));
    expect(soap, contains('Test &amp;amp; TV'));
  });

  test('live casting prefers HLS TS with AVC over the selected FLV stream', () {
    final source = findLiveDlnaSource([
      Stream(
        protocolName: 'http_stream',
        format: [
          Format(formatName: 'flv', codec: [codec('avc')]),
        ],
      ),
      Stream(
        protocolName: 'http_hls',
        format: [
          Format(
            formatName: 'fmp4',
            codec: [codec('avc', baseUrl: '/live/fmp4-avc.m3u8')],
          ),
          Format(
            formatName: 'ts',
            codec: [
              codec('hevc', baseUrl: '/live/ts-hevc.m3u8'),
              codec('avc', baseUrl: '/live/ts-avc.m3u8'),
            ],
          ),
        ],
      ),
    ]);

    expect(source, isNotNull);
    expect(source!.type, VideoMime.hls);
    expect(source.url, 'https://live.example.com/live/ts-avc.m3u8?token=1');
  });

  test('live casting returns null when no HLS source is available', () {
    expect(
      findLiveDlnaSource([
        Stream(
          protocolName: 'http_stream',
          format: [
            Format(formatName: 'flv', codec: [codec('avc')]),
          ],
        ),
      ]),
      isNull,
    );
    expect(liveDlnaMimeType('flv'), VideoMime.flv);
    expect(liveDlnaMimeType('ts'), VideoMime.ts);
    expect(liveDlnaMimeType('fmp4'), VideoMime.mp4);
  });

  test('DLNA SOAP faults are surfaced to the user', () {
    expect(
      () => throwIfDlnaFault(
        '<s:Envelope><s:Body><s:Fault><faultcode>501</faultcode></s:Fault></s:Body></s:Envelope>',
      ),
      throwsFormatException,
    );
    expect(describeDlnaError(const FormatException('设备拒绝了播放地址')), '设备拒绝了播放地址');
    expect(
      describeDlnaError(
        Exception('request https://tv/control error , status 500 token=secret'),
      ),
      'HTTP 500',
    );
    expect(
      () => throwIfDlnaFault('<s:Envelope><s:Body>OK</s:Body></s:Envelope>'),
      returnsNormally,
    );
  });
}
