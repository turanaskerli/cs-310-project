import 'package:flutter_test/flutter_test.dart';
import 'package:roommate_finder/models/answer_set.dart';
import 'package:roommate_finder/models/question.dart';
import 'package:roommate_finder/providers/auth_provider.dart';
import 'package:roommate_finder/providers/questionnaire_provider.dart';
import 'package:roommate_finder/services/mock/mock_auth_service.dart';
import 'package:roommate_finder/services/mock/mock_questionnaire_service.dart';
import 'package:roommate_finder/services/questionnaire_service.dart';

import '../helpers/test_data.dart';

/// A questionnaire service that fails until [failing] is turned off.
class _FailingService extends MockQuestionnaireService {
  bool failing = true;

  _FailingService() : super(bundle: FileAssetBundle(), delay: Duration.zero);

  @override
  Future<AnswerSet?> getMyAnswers() async {
    if (failing) throw Exception('offline');
    return super.getMyAnswers();
  }
}

void main() {
  QuestionnaireService mock({AnswerSet? saved}) => MockQuestionnaireService(
    bundle: FileAssetBundle(),
    delay: Duration.zero,
    initialAnswers: saved,
  );

  test('loads the questions and the saved answers', () async {
    final provider = QuestionnaireProvider(
      service: mock(saved: const AnswerSet(answers: {'q1': 2})),
    );
    addTearDown(provider.dispose);

    await provider.load();

    expect(provider.error, isNull);
    expect(provider.isLoading, isFalse);
    expect(provider.sections, isNotEmpty);
    expect(provider.answers?.answers, {'q1': 2});
    expect(provider.isSubmitted, isFalse);
  });

  test('keeps a load error for the error view, then retries', () async {
    final service = _FailingService();
    final provider = QuestionnaireProvider(service: service);
    addTearDown(provider.dispose);

    await provider.load();
    expect(provider.error, isNotNull);

    service.failing = false;
    await provider.load();
    expect(provider.error, isNull);
    expect(provider.sections, isNotNull);
  });

  test('a saved draft merges into the shared answers', () async {
    final provider = QuestionnaireProvider(
      service: mock(saved: const AnswerSet(answers: {'q1': 1})),
    );
    addTearDown(provider.dispose);
    await provider.load();

    await provider.saveDraft({'q2': 3}, dealbreakers: ['smoking']);

    expect(provider.answers?.answers, {'q1': 1, 'q2': 3});
    expect(provider.answers?.dealbreakers, ['smoking']);
    expect(provider.answers?.isDraft, isTrue);
  });

  test('submitting marks the answers final', () async {
    final service = mock();
    final provider = QuestionnaireProvider(service: service);
    addTearDown(provider.dispose);
    await provider.load();
    var notified = 0;
    provider.addListener(() => notified++);

    await provider.submit(firstOptionAnswers(), const []);

    expect(provider.isSubmitted, isTrue);
    expect(notified, greaterThan(0));
    expect((await service.getMyAnswers())?.isDraft, isFalse);
  });

  test('drops the answers when another student signs in', () async {
    final authService = MockAuthService(delay: Duration.zero);
    final auth = AuthProvider(authService);
    addTearDown(auth.dispose);
    await auth.logIn(email: 'a@sabanciuniv.edu', password: 'password123');
    await pumpEventQueue();

    final provider = QuestionnaireProvider(
      service: mock(saved: const AnswerSet(answers: {'q1': 1})),
      auth: auth,
    );
    addTearDown(provider.dispose);
    await provider.load();
    expect(provider.answers, isNotNull);
    final List<QuestionSection>? sections = provider.sections;

    await auth.logOut();
    await pumpEventQueue();

    expect(provider.answers, isNull);
    // The questions are the same for everyone, so they stay.
    expect(provider.sections, same(sections));
  });
}
