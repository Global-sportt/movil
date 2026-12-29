import 'package:dio/dio.dart';
import 'package:movil/core/api.dart';
import 'package:movil/features/discovery/courts_repository.dart';

const query = (slug: 'sede-prueba', date: '2027-01-04', spaceId: null);
const courtId = 'cancha-prueba';
const invalidDate = '2027-02-30';
const timezone = 'America/Bogota';
const currency = 'COP';
Json availability() => {
  'date': query.date,
  'timezone': timezone,
  'currency': currency,
  'spaces': [
    {
      'id': courtId,
      'name': 'Cancha principal',
      'slug': 'principal',
      'sport': 'Fútbol',
      'presentationImageUrl': 'https://example.test/cancha.png',
      'slots': [
        {
          'startsAt': '2027-01-04T15:00:00Z',
          'endsAt': '2027-01-04T16:00:00Z',
          'priceMinor': '9007199254740993',
          'currency': currency,
          'available': true,
        },
      ],
    },
  ],
};

class CourtsMock {
  Json response = availability();
  int? status;
  DioExceptionType? error;
  final requests = <RequestOptions>[];
  late final api = Api(
    Dio(BaseOptions(baseUrl: 'https://example.test/api/v1/'))
      ..interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) {
            requests.add(options);
            if (status != null || error != null) {
              handler.reject(
                DioException(
                  requestOptions: options,
                  type: error ?? DioExceptionType.badResponse,
                  response: Response<Object?>(
                    requestOptions: options,
                    statusCode: status,
                  ),
                ),
              );
            } else {
              handler.resolve(
                Response<Object?>(
                  requestOptions: options,
                  data: response,
                  statusCode: 200,
                ),
              );
            }
          },
        ),
      ),
  );
  late final repository = CourtsRepository(api);
}
