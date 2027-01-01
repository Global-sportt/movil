# Global Sport · móvil

Aplicación para Android e iOS. Identificador provisional `com.globalsport.movil`.
El primer flujo cubre creación de usuario, inicio de sesión con correo o
celular (código por WhatsApp), recuperación de contraseña, elección de ubicación
y consulta inicial de sedes. Los perfiles de gestión tienen una pantalla de
acceso propia que remite al portal web.

## Requisitos

- Flutter estable **3.50.4**, Dart **3.14.4**. Usa la versión de `.fvmrc` con FVM
  o agrega el directorio `bin` de ese SDK al PATH.
- Android SDK 36, JDK 21, un dispositivo o un emulador con Google APIs.
- Para iOS necesitas macOS, Xcode y un simulador. Las pruebas en un teléfono
  físico requieren configurar la firma del equipo en Xcode.

```sh
flutter doctor -v
flutter pub get --enforce-lockfile
flutter devices
```

## Ejecución

En VS Code selecciona **Global Sport · Pruebas** o **Global Sport · Desarrollo Android** en Ejecutar y depurar.

Usa el identificador que muestre `flutter devices`. En Android, si el SDK se
instaló en D en Windows, puedes ejecutar primero en PowerShell
`$env:Path = "D:\flutter\bin;" + $env:Path`.

```sh
# Android con API local en el equipo anfitrión del emulador
flutter run -d emulator-5554 --dart-define-from-file=config/development.json

# Simulador iOS con API local
open -a Simulator
BYPASS_PERMISSION_LOCATION_ALWAYS=1 flutter run -d <id-ios> --dart-define-from-file=config/development.json --dart-define=API_BASE_URL=http://127.0.0.1:3000/api/v1/ --dart-define=WEB_APP_URL=http://127.0.0.1:5173

# Pruebas en Android o iOS
flutter run -d <id> --dart-define-from-file=config/testing.json

# Producción, solo después de confirmar el dominio y configurar firma
flutter run -d <id> --release --dart-define-from-file=config/production.json --dart-define=API_BASE_URL=<url-https-aprobada> --dart-define=WEB_APP_URL=<url-https-del-portal-aprobada>
```

El entorno de pruebas usa la URL pública aportada por el equipo. `WEB_APP_URL`
es la base del portal web de Global Sport y se usa para abrir el pago de una
reserva con tarjeta en `/pagar/reserva/:bookingId`, sin credenciales en la URL.
Desarrollo, pruebas y producción exigen una URL explícita; la API y el portal
deben ser HTTPS (solo desarrollo admite HTTP en hosts locales como
`10.0.2.2`, `127.0.0.1` o `localhost`). Una configuración incompleta impide
iniciar el cliente. Los archivos JSON se incluyen al compilar. Nunca guardes
claves, tokens ni contraseñas en ellos.

Desde el acceso, toca **Comprobar conexión**. Se muestra el entorno y el
servidor, y se consulta `GET auth/providers` sin credenciales. Para entrar,
usa una cuenta del entorno correspondiente. La ubicación es opcional y solo
se solicita en primer plano después de pulsar **Permitir ubicación**.

## Arquitectura

- `lib/app` inicia la aplicación y aplica los controles de sesión y rol con
  go_router. La API sigue siendo responsable de autorizar las operaciones.
- `lib/core` centraliza tema, configuración, cliente Dio y fallos de transporte.
- `lib/features` organiza cada funcionalidad. Las vistas observan el estado
  mediante Riverpod. Los modelos de vista coordinan acciones y los repositorios
  leen datos y adaptan las respuestas de la API.
- `test/<módulo>` reúne pruebas. Los datos ficticios y los dobles de las
  dependencias se definen en `test/<módulo>/mocks/`.

El acceso envía `client=mobile` y conserva la contraseña exacta. Solo se
persiste el token de renovación mediante flutter_secure_storage, separado
por entorno y servidor. El token de acceso queda en memoria. En cada renovación
se vuelve a consultar `GET me/establishments`. Las membresías activas
`owner` tienen prioridad sobre `staff`. Sin ellas el perfil es Cliente.
Una consulta fallida no concede permisos. Cerrar sesión elimina la credencial
local antes de solicitar la revocación remota.

El Cliente entra a **Mis reservas** desde el inicio. La vista consume
`GET /me/bookings` con paginación por cursor (`limit`, `cursor`, `nextCursor`,
`hasMore`), conserva el orden de la API y separa **Próximas** (estado activo y
franja aún vigente) de **Historial** usando los estados e instantes recibidos.
Cada tarjeta muestra cancha, sede, fecha, franja, estado y valor en la zona
horaria y moneda del establecimiento; si la API todavía no envía las
extensiones de la reserva se usan los respaldos del cliente web. El detalle
consulta `GET /me/bookings/:id` y separa *Estado de la reserva* de *Estado del
pago* (nunca da por pagada una reserva solo por estar confirmada). Cancelar
solo se ofrece en reservas propias pendientes o confirmadas antes de su hora
de inicio, pide confirmación y usa `POST /me/bookings/:id/cancel`; un 404 o 409
recarga detalle y listado, y al cancelar se refrescan el listado y la
disponibilidad de canchas. Al volver a la vista se actualizan los datos.

Con permiso se consultan recomendaciones en `GET me/venues`. La selección
manual usa `GET auth/residence-cities` y `GET public/establishments`
con filtro de ciudad. La app mantiene el orden de la API y no calcula distancias.

La ficha de la sede consulta `GET public/establishments/:slug/availability`
para la fecha elegida y muestra cada cancha activa con sus franjas disponibles
y el precio exacto en la moneda del establecimiento. La fecha se puede cambiar
con los controles del día o con el calendario; los estados de carga, error y
reintento, la sede sin canchas y la cancha sin franjas tienen mensajes propios.

El Cliente abre **Nueva reserva** desde una cancha de la sede. El selector de
fechas consulta `GET public/establishments/:slug/availability` con `date` y
`spaceId` (mantiene la cancha al cambiar de día) y marca cada día como *Con
horarios*, *Sin horarios* o *Por consultar* solo después de consultarlo; una
respuesta tardía de otro día no reemplaza las franjas visibles. Elegir fecha,
franja libre y medio de pago (efectivo, transferencia o tarjeta) crea la
reserva con `POST bookings` enviando `spaceId`, los límites ISO exactos,
`paymentMethod` y un `Idempotency-Key` por intento. Ante un fallo de red se
reintenta la misma solicitud con la misma clave; ante `409 SLOT_TAKEN` se avisa,
se limpia la franja y se renueva la disponibilidad; si ya no quedan horarios se
muestra **No quedan horarios disponibles para esta fecha** y **Elegir otra
fecha** conservando sede y cancha; ante `409 IDEMPOTENCY_KEY_REUSED` se busca la
reserva previa en `GET me/bookings` y no se crea otra. La confirmación muestra
el estado devuelto por el servidor, el código, la fecha/hora en la zona del
establecimiento y el total en su moneda. La app solo muestra acciones de reserva
propias del Cliente y nunca expone aprobación, denegación ni recaudo.

### Pago de la reserva

**Pago de la reserva** (`BookingPaymentPage`) se abre desde la confirmación de
Nueva reserva y desde el detalle de una reserva propia. Consulta
`GET me/bookings/:id` y muestra código, establecimiento, cancha, fecha/horario
en la zona de la sede, valor/moneda y, por separado, el estado de la reserva y
el del pago:

- **Tarjeta**: reserva pendiente de pago con bloqueo temporal (`expiresAt`).
  Muestra la cuenta regresiva en `mm:ss` (tope de 8 minutos del contrato), el
  estado *Pago en curso* y **Abrir enlace de pago**, que abre
  `WEB_APP_URL/pagar/reserva/:bookingId` en el navegador sin credenciales en la
  URL. Antes de abrir o reabrir comprueba en la API que la reserva sigue
  pendiente y vigente. Al reanudar la app refresca con un sondeo acotado y solo
  la respuesta de la API confirma o cierra el pago; el retorno del navegador por
  sí solo no acredita nada. Al vencer deshabilita el enlace y ofrece **Elegir
  horario**, que vuelve a Nueva reserva con la misma sede, cancha, fecha y
  medio; **Volver a elegir esta franja** aparece únicamente si la disponibilidad
  actualizada aún muestra libre la franja anterior y así se crea una reserva
  nueva con su propio plazo y enlace.
- **Transferencia**: consulta `GET me/bookings/:id/transfer-instructions`,
  muestra la llave congelada de la reserva y la acción **Copiar llave** (con
  aviso de copiado), y trata carga, llave no disponible y error con
  **Reintentar**. La confirmación de la reserva no se presenta como comprobante
  de pago. Para reservas propias confirmadas por transferencia depende del
  contrato de la API que habilita la llave en estado confirmado.
- **Efectivo**: muestra valor, moneda e indicaciones para pagar en el
  establecimiento, con estado de reserva y de pago separados, sin enlace web ni
  llave de transferencia.

## Acceso, registro y código por WhatsApp

La pantalla de acceso tiene un solo campo para **correo o celular**:

- Un correo ingresa con contraseña (`POST auth/login`).
- Un celular (10 dígitos, empieza por 3; se acepta `+57`) pide un código de 6
  dígitos por WhatsApp: `POST auth/whatsapp/code` con `{ phone }` —solo el
  celular— y, al verificarlo, `POST auth/whatsapp/verify` con
  `{ phone, code, client: 'mobile' }`, que responde la misma sesión que
  `auth/login` (access token, refresh token y usuario). El código vence a los 15
  minutos, sirve una sola vez y la API solo lo envía si el celular tiene una
  cuenta activa (la respuesta es genérica en cualquier caso). La API exige un
  celular, así que una cédula no abre este flujo. Toda la superficie HTTP vive en
  `lib/features/auth/session_repository.dart` y los identificadores se normalizan
  y clasifican en `lib/features/auth/login_identifier.dart`.

El enlace **Crear usuario** abre `/registro`
(`lib/features/auth/register_page.dart`), que replica el formulario del portal
web y el DTO `RegisterDto`: nombres, apellidos, cédula, correo, fecha de
nacimiento (mayor de 13 años), sexo, dirección, ciudad DIVIPOLA de
`GET auth/residence-cities` y contraseña de 12 a 128 caracteres. Envía
`POST auth/register` y recuerda que el primer ingreso exige verificar el correo.
`RegisterInput` y el catálogo de ciudades viven en
`lib/features/auth/register_repository.dart`.

La marca usa los recursos oficiales de Global Sport: `assets/logo.png` (icono),
`assets/logo-wordmark.png` (lockup azul para fondos claros) y
`assets/logo-white.png` (lockup blanco y lima para fondos azul marino, como el
encabezado del acceso). El splash de Android
(`android/app/src/main/res/drawable*/launch_logo.png` y
`launch_background.xml`) y el de iOS (`LaunchImage.imageset` y
`LaunchScreen.storyboard`) muestran el logo blanco sobre el azul de la marca.

## Calidad

```sh
dart format --output=none --set-exit-if-changed lib test
flutter analyze --fatal-infos
flutter test --coverage
flutter build apk --debug --dart-define-from-file=config/testing.json
# Solo en macOS
BYPASS_PERMISSION_LOCATION_ALWAYS=1 flutter build ios --simulator --debug --dart-define-from-file=config/testing.json
```

En Windows, si Kotlin informa `Could not close incremental caches` con el
repositorio y la caché de paquetes en unidades distintas, abre una terminal
de PowerShell nueva y ejecuta la compilación en esa terminal.

```powershell
[Environment]::SetEnvironmentVariable('ORG_GRADLE_PROJECT_kotlin.incremental', 'false', 'Process')
flutter build apk --debug --dart-define-from-file=config/testing.json
```

GitHub Actions ejecuta las comprobaciones al abrir un PR y al actualizar
`main` o `develop`. La compilación de verificación no publica la app.
Antes de distribuir, confirma los identificadores de ambas tiendas, la
firma de producción y la URL definitiva.

## SonarQube Cloud

El flujo SonarCloud analiza `lib/` con pruebas en `test/` y cobertura LCOV de Flutter.
El CI móvil valida el informe aunque Sonar esté desactivado.

1. Importar `Global-sportt/movil` en la organización `global-sportt` con la clave
   `Global-sportt_movil`, rama principal `develop` y Automatic Analysis desactivado.
2. En GitHub Actions guardar el secreto `SONAR_TOKEN` con permiso de análisis del
   proyecto y definir la variable del repositorio `SONAR_ENABLED=true`.
3. Ejecutar SonarCloud sobre `develop` al disponer del flujo en esa rama para
   establecer la referencia. El análisis se ejecuta en pushes y PR internos
   hacia `develop` y `main`. Espera hasta 300 segundos por el Quality Gate.

Para comprobar el informe localmente desde la raíz con Bash o Git Bash,
ejecutar `flutter test --coverage` y después `bash scripts/check-lcov.sh`.

## Disponibilidad y monedas

El calendario renueva sus límites al cambiar de día, al reanudar la app y antes
de seleccionar una fecha. Conserva una selección futura que siga dentro del
intervalo permitido. Si la selección ya pasó, se ajusta al día actual; si supera
el horizonte de 60 días, se ajusta a la última fecha permitida.

La API define los precios como unidades menores en texto y permite monedas ISO
de tres letras, asociadas a la sede. Se verificó el contrato de develop de la API
en el commit 2dba2b6078982bd38141bb5d319900e4999e64fe, en
src/modules/spaces/slot-generator.types.ts y
src/modules/spaces/dto/price-rules.dto.ts.

### Contrato monetario compartido

COP se expresa en pesos enteros: `45000` representa $45.000, sin dividir por 100. Las demás monedas usan la tabla ISO 4217 explícita compartida con API y cliente. Los campos `Minor` conservan su nombre por compatibilidad.

La adopción de pesos enteros depende de [cliente #42](https://github.com/Global-sportt/cliente/pull/42) y [API #94](https://github.com/Global-sportt/api/pull/94). No desplegar sobre tarifas antiguas en centavos. Los datos actuales son de prueba: reconfigurar las tarifas y crear nuevas reservas y saldos antes de probar cobros. No dividir globalmente por 100, porque otros flujos ya usan pesos enteros.

La cobertura del PR de pago de reservas y sus dependencias de API se documentan en [la revisión frente a ClickUp](docs/revision-reservas-pr9.md).
