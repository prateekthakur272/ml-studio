import 'dart:async';

import 'package:grpc/grpc.dart';
import 'package:ml_studio_domain/ml_studio_domain.dart';
import 'package:ml_studio_ipc/ml_studio_ipc.dart';
import 'package:ml_studio_ipc/src/generated/mlstudio/runtime/v1/camera.pbgrpc.dart'
    as pb;
import 'package:ml_studio_ipc/src/generated/mlstudio/runtime/v1/inspector.pbgrpc.dart'
    as pb;
import 'package:test/test.dart';

const _stats =
    '{"min":-1.5,"max":"inf","mean":0.25,"std":"nan","nan_count":2,'
    '"inf_count":1,"zero_count":3,"element_count":100,"exact":false,'
    '"sampled_elements":50}';

class _Service extends pb.InspectorServiceBase {
  pb.ReadTensorSliceRequest? sliceRequest;
  final statsStarted = Completer<void>();
  final statsCancelled = Completer<void>();

  @override
  Future<pb.ReadTensorSliceResponse> readTensorSlice(
    ServiceCall call,
    pb.ReadTensorSliceRequest request,
  ) async {
    sliceRequest = request;
    if (request.tensorName == 'unsafe') {
      call.trailers!['x-mlstudio-error-code'] =
          'UNSAFE_FORMAT_REQUIRES_CONSENT';
      throw const GrpcError.invalidArgument(
        'This file asks Python to run code. It was not loaded.',
      );
    }
    return pb.ReadTensorSliceResponse(
      dtype: 'float32',
      shape: request.lengths,
      valuesJson: '[1.5,"nan","-inf",2]',
      exact: true,
      note: 'as stored',
    );
  }

  @override
  Future<pb.GetTensorStatsResponse> getTensorStats(
    ServiceCall call,
    pb.GetTensorStatsRequest request,
  ) async {
    if (request.tensorName == 'slow') {
      statsStarted.complete();
      while (!call.isCanceled) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      statsCancelled.complete();
    }
    return pb.GetTensorStatsResponse(statsJson: _stats);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// A camera service that lacks the method, as an older runtime would.
class _Camera extends pb.CameraServiceBase {
  @override
  Future<pb.ListCamerasResponse> listCameras(
    ServiceCall call,
    pb.ListCamerasRequest request,
  ) async => throw const GrpcError.unimplemented('Method not implemented!');
}

void main() {
  late Server server;
  late _Service service;
  late RuntimeClient client;

  setUp(() async {
    service = _Service();
    server = Server.create(services: [service, _Camera()]);
    await server.serve(address: '127.0.0.1', port: 0);
    client = RuntimeClient(
      ClientChannel(
        '127.0.0.1',
        port: server.port!,
        options: const ChannelOptions(
          credentials: ChannelCredentials.insecure(),
        ),
      ),
      'token',
    );
  });
  tearDown(() async {
    await client.close();
    await server.shutdown();
  });

  test('reads a slice and decodes non-finite values', () async {
    final slice = await client.readTensorSlice(
      '/m.gguf',
      'w',
      starts: [0, 1],
      lengths: [2, 2],
    );
    expect(service.sliceRequest!.starts.map((v) => v.toInt()), [0, 1]);
    expect(service.sliceRequest!.path, '/m.gguf');
    expect(slice.shape, [2, 2]);
    expect(slice.values.first, 1.5);
    expect((slice.values[1] as double).isNaN, isTrue);
    expect(slice.values[2], double.negativeInfinity);
    expect(slice.exact, isTrue);
    expect(slice.note, 'as stored');
  });

  test('parses statistics', () async {
    final stats = await client.getTensorStats('/m', 'w');
    expect(stats.min, -1.5);
    expect(stats.max, double.infinity);
    expect(stats.std!.isNaN, isTrue);
    expect((stats.nanCount, stats.infCount, stats.zeroCount), (2, 1, 3));
    expect((stats.elementCount, stats.sampledElements), (100, 50));
    expect(stats.exact, isFalse);
  });

  test('adapter errors keep their code and message', () async {
    await expectLater(
      client.readTensorSlice('/m', 'unsafe'),
      throwsA(
        isA<AppError>()
            .having(
              (e) => e.code,
              'code',
              ErrorCode.unsafeFormatRequiresConsent,
            )
            .having((e) => e.message, 'message', contains('not loaded')),
      ),
    );
  });

  test('a method the worker lacks fails in words', () async {
    await expectLater(
      client.listCameras(),
      throwsA(
        isA<AppError>().having(
          (e) => e.message,
          'message',
          contains('does not support this yet'),
        ),
      ),
    );
  });

  test('cancelling statistics cancels the call on the wire', () async {
    final cancel = Completer<void>();
    final result = client.getTensorStats(
      '/m',
      'slow',
      cancelWhen: cancel.future,
    );
    final check = expectLater(
      result,
      throwsA(
        isA<AppError>().having((e) => e.code, 'code', ErrorCode.taskCancelled),
      ),
    );
    await service.statsStarted.future;
    cancel.complete();
    await check;
    await service.statsCancelled.future.timeout(const Duration(seconds: 5));
  });

  test('slice documents of the wrong kind are rejected', () {
    TensorSlice parse(String json) => TensorSlice.parse(
      dtype: 'uint64',
      shape: [1],
      valuesJson: json,
      exact: true,
    );
    expect(() => parse('{}'), throwsFormatException);
    expect(() => parse('nope'), throwsFormatException);
    expect(
      () => parse('[${List.filled(4097, 0).join(',')}]'),
      throwsFormatException,
    );
    expect(parse('[9223372036854775807]').exact, isTrue);
    expect(parse('[18446744073709551615]').exact, isFalse);
  });

  test('statistics never claim exactness the worker did not state', () {
    final stats = TensorStatsResult.parse('{"element_count": 4}');
    expect(stats.exact, isFalse);
    expect(stats.min, isNull);
    expect(stats.sampledElements, 4);
  });
}
