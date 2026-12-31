import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api.dart';

/// Municipio del catálogo DIVIPOLA que entrega `GET auth/residence-cities`.
typedef ResidenceCity = ({String code, String name, String department});

/// Datos que exige `POST auth/register`, con los mismos límites que el DTO de
/// la API (`RegisterDto`).
class RegisterInput {
  const RegisterInput({
    required this.firstName,
    required this.lastName,
    required this.nationalId,
    required this.email,
    required this.residenceAddress,
    required this.residenceCityCode,
    required this.residenceCity,
    required this.birthDate,
    required this.sex,
    required this.password,
  });

  final String firstName;
  final String lastName;
  final String nationalId;
  final String email;
  final String residenceAddress;
  final String residenceCityCode;
  final String residenceCity;
  final String birthDate;
  final String sex;
  final String password;

  Json toJson() => {
    'firstName': firstName,
    'lastName': lastName,
    'nationalId': nationalId,
    'email': email,
    'residenceAddress': residenceAddress,
    'residenceCountry': 'CO',
    'residenceCityCode': residenceCityCode,
    'residenceCity': residenceCity,
    'birthDate': birthDate,
    'sex': sex,
    'password': password,
  };
}

class RegisterRepository {
  RegisterRepository(this._api);
  final Api _api;

  Future<List<ResidenceCity>> cities() async {
    final list = await _api.get<List<dynamic>>('auth/residence-cities');
    return list.whereType<Json>().map((item) {
      final code = item['code'];
      final name = item['name'];
      final department = item['department'];
      if (code is! String || name is! String || department is! String) {
        throw const Failure(Problem.invalidData);
      }
      return (code: code, name: name, department: department);
    }).toList();
  }

  /// Crea la cuenta. La API responde un mensaje genérico y envía el correo de
  /// verificación antes del primer ingreso.
  Future<String> register(RegisterInput input) async {
    final result = await _api.post<Json>('auth/register', input.toJson());
    final message = result['message'];
    if (message is! String || message.trim().isEmpty) {
      throw const Failure(Problem.invalidData);
    }
    return message;
  }
}

final registerRepositoryProvider = Provider(
  (ref) => RegisterRepository(ref.watch(apiProvider)),
);

final residenceCitiesProvider = FutureProvider.autoDispose<List<ResidenceCity>>(
  (ref) => ref.watch(registerRepositoryProvider).cities(),
  retry: (_, _) => null,
);
