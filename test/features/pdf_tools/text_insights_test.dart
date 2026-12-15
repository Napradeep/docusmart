import 'package:docusmart/features/pdf_tools/domain/text_insights.dart';
import 'package:flutter_test/flutter_test.dart';

const _contract = [
  'Service agreement between Asha Traders and Ravi Kumar. '
      'This agreement starts on 1 January 2027. '
      'The weather was pleasant on the day it was signed.',
  'Payment terms. The monthly fee is 12,000 rupees. '
      'Payment is due on the fifth day of every month. '
      'Late payment adds a fee of 500 rupees per week.',
  'Ending the agreement. Either party may end the agreement with 30 days '
      'notice in writing. The notice must be sent by registered post.',
];

void main() {
  group('sentences', () {
    test('splits on sentence ends and blank lines, drops fragments', () {
      expect(
        TextInsights.sentences(
          'First full sentence is here. Second one is here too!\n\n'
          'Page 3\n\nA third sentence follows after a gap.',
        ),
        [
          'First full sentence is here.',
          'Second one is here too!',
          'A third sentence follows after a gap.',
        ],
      );
    });

    test('keeps headings apart and joins wrapped lines', () {
      expect(
        TextInsights.sentences(
          'Rent and deposit\nThe monthly rent is 18,000 rupees and it is\n'
          'paid by bank transfer every month.\nPage 2 of 3',
        ),
        [
          'The monthly rent is 18,000 rupees and it is paid by bank '
              'transfer every month.',
        ],
      );
    });

    test('works for Tamil text', () {
      expect(
        TextInsights.sentences(
          'இந்த ஒப்பந்தம் ஜனவரி மாதம் தொடங்குகிறது. மாத கட்டணம் பன்னிரண்டாயிரம் ரூபாய் ஆகும்.',
        ),
        hasLength(2),
      );
    });
  });

  group('key points', () {
    test('keeps the main sentences, in reading order, with pages', () {
      final result = TextInsights.keyPoints(_contract, maxPoints: 3);
      expect(result.points, hasLength(3));
      final pages = result.points.map((p) => p.pageNumber).toList();
      expect(pages, orderedEquals([...pages]..sort()));
      expect(
        result.points.map((p) => p.text),
        isNot(contains(contains('weather'))),
      );
      expect(result.keywords, containsAll(['payment', 'agreement']));
      // Shown as written, not as the stem used for matching.
      expect(result.keywords, contains('rupees'));
      expect(result.keywords, isNot(contains('rupe')));
    });

    test('pieces of numbers are not key words', () {
      final result = TextInsights.keyPoints([
        'Salary credit 1,20,000.00 on 01-12-2026. Rent paid 1,20,000.00 on '
            '03-12-2026. Salary credit again 2,000.00 in 2026.',
      ]);
      expect(result.keywords, contains('salary'));
      expect(result.keywords, everyElement(isNot(matches(RegExp(r'^\d+$')))));
    });

    test('skips repeated sentences and handles no text', () {
      final result = TextInsights.keyPoints([
        'The invoice total is 900 rupees for March. '
            'The invoice total is 900 rupees for March. '
            'Delivery happens within three working days of the order.',
      ], maxPoints: 3);
      expect(result.points, hasLength(2));
      expect(TextInsights.keyPoints(['', '  ']).points, isEmpty);
    });

    test('asText lists points with pages', () {
      final text = TextInsights.keyPoints(_contract, maxPoints: 2).asText('C');
      expect(text, startsWith('Key points: C'));
      expect(text, contains('(page '));
    });
  });

  group('ask', () {
    final index = PassageIndex.build(_contract);

    test('finds the passage that answers the question first', () {
      final matches = index.search('When is the payment due?');
      expect(matches, isNotEmpty);
      expect(matches.first.snippet.pageNumber, 2);
      expect(matches.first.snippet.text, contains('due on the fifth day'));
      expect(matches.first.matchedWords, containsAll(['payment', 'due']));
    });

    test('matches other word forms', () {
      expect(
        index.search('how do I end it with notices').first.snippet.pageNumber,
        3,
      );
    });

    test('finds Tamil words even when their ending changes', () {
      final tamil = PassageIndex.build([
        'நிறுவனம் ஊழியர்களின் சம்பளத்தை மாதம் ஐந்தாம் தேதி வழங்கும். '
            'விடுப்பு விதிகள் தனியாக உள்ளன.',
        'அலுவலகம் காலை ஒன்பது மணிக்கு திறக்கும்.',
      ]);
      final matches = tamil.search('சம்பளம் எப்போது?');
      expect(matches.first.snippet.pageNumber, 1);
      expect(
        PassageIndex.wordMatches('சம்பளத்தை', matches.first.matchedWords),
        isTrue,
      );
    });

    test('no match, empty question and empty document give nothing', () {
      expect(index.search('submarine volcano'), isEmpty);
      expect(index.search('what is the'), isEmpty);
      expect(PassageIndex.build(['']).search('payment'), isEmpty);
    });

    test('short pages without sentences are still searchable', () {
      final short = PassageIndex.build(['Total: 4,500']);
      expect(short.search('total').single.snippet.text, 'Total: 4,500');
    });

    test('marks passages holding only part of the question', () {
      final index = PassageIndex.build([
        'The tenant keeps the flat clean. Pets are allowed with permission.',
      ]);
      final partial = index.search('Can I keep a dog?').single;
      expect(partial.matchedWords, {'keep'});
      expect(partial.isPartial, isTrue);
      expect(index.search('keep the flat clean').single.isPartial, isFalse);
    });
  });
}
