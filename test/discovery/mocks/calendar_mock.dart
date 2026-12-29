final beforeMidnight = DateTime(2027, 1, 4, 23, 59, 59);
final afterMidnight = DateTime(2027, 1, 5);
final afterResume = DateTime(2027, 1, 7);
const prices = [
  (minor: '1000', currency: 'JPY', expected: 'JPY 1.000'),
  (minor: '1000', currency: 'KWD', expected: 'KWD 1,000'),
  (minor: '1000', currency: 'COP', expected: 'COP 10,00'),
  (
    minor: '9007199254740993',
    currency: 'COP',
    expected: 'COP 90.071.992.547.409,93',
  ),
];
