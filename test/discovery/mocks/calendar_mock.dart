final beforeMidnight = DateTime(2027, 1, 4, 23, 59, 59);
final afterMidnight = DateTime(2027, 1, 5);
final afterResume = DateTime(2027, 1, 7);
const prices = [
  (minor: '12345', currency: 'CLF', expected: 'CLF 1,2345'),
  (minor: '1234', currency: 'USD', expected: 'USD 12,34'),
  (minor: '1000', currency: 'JPY', expected: 'JPY 1.000'),
  (minor: '1000', currency: 'KWD', expected: 'KWD 1,000'),
  (minor: '1000', currency: 'COP', expected: 'COP 1.000'),
  (
    minor: '9007199254740993',
    currency: 'COP',
    expected: 'COP 9.007.199.254.740.993',
  ),
];

final futureSelection = DateTime(2027, 1, 10);
