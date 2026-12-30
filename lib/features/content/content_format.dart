const _weekdays = ['lun', 'mar', 'mié', 'jue', 'vie', 'sáb', 'dom'];
const _months = [
  'ene',
  'feb',
  'mar',
  'abr',
  'may',
  'jun',
  'jul',
  'ago',
  'sep',
  'oct',
  'nov',
  'dic',
];

/// Fecha local legible para noticias y eventos, p. ej. `sáb 5 dic 2026`.
/// Convierte el instante a la hora del móvil para que lista y detalle
/// coincidan aunque la API entregue los valores en UTC.
String contentDateLabel(DateTime date) {
  final local = date.toLocal();
  return '${_weekdays[local.weekday - 1]} ${local.day} '
      '${_months[local.month - 1]} ${local.year}';
}

/// Hora local `HH:mm`, usada en la fecha de un evento.
String contentTimeLabel(DateTime date) {
  final local = date.toLocal();
  return '${local.hour.toString().padLeft(2, '0')}:'
      '${local.minute.toString().padLeft(2, '0')}';
}
