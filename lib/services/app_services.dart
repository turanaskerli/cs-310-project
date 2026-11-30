import 'package:firebase_auth/firebase_auth.dart';

import 'auth_service.dart';
import 'chat_service.dart';
import 'connection_service.dart';
import 'firebase/firebase_auth_service.dart';
import 'firebase/firebase_chat_service.dart';
import 'firebase/firebase_connection_service.dart';
import 'firebase/firebase_match_service.dart';
import 'firebase/firebase_questionnaire_service.dart';
import 'firebase/firebase_report_service.dart';
import 'match_service.dart';
import 'mock/mock_auth_service.dart';
import 'mock/mock_chat_service.dart';
import 'mock/mock_connection_service.dart';
import 'mock/mock_match_service.dart';
import 'mock/mock_questionnaire_service.dart';
import 'mock/mock_report_service.dart';
import 'mock/mock_user_service.dart';
import 'questionnaire_service.dart';
import 'report_service.dart';
import 'user_service.dart';

/// The service implementations the screens use. Mocks for now; in Step 3
/// each owner swaps in the Firebase version here, one line per service.
///
/// Tests can assign a different implementation before pumping a screen.
class AppServices {
  AppServices._();

  static AuthService auth = MockAuthService();
  static UserService users = MockUserService();
  static QuestionnaireService questionnaire = MockQuestionnaireService();
  static MatchService matches = MockMatchService();
  static ReportService reports = MockReportService();

  /// The mock chat updates the mock connections' last message and unread
  /// count, so both mocks share one instance.
  static final MockConnectionService _mockConnections = MockConnectionService();

  static ConnectionService connections = _mockConnections;
  static ChatService chat = MockChatService(connections: _mockConnections);

  /// Swaps in the services that have a Firebase version. `main` calls this
  /// once Firebase has started; tests never do, so they keep the mocks.
  static void useFirebase() {
    auth = FirebaseAuthService();

    // Requests and chat need a signed-in student, and only signed-in
    // screens use them (ConnectionsProvider waits for one), so they use
    // Firestore without a mock fallback.
    connections = FirebaseConnectionService();
    chat = FirebaseChatService();

    final mockQuestionnaire = questionnaire;
    final firebaseQuestionnaire = FirebaseQuestionnaireService();
    final mockReports = reports;
    final firebaseReports = FirebaseReportService();
    final mockMatches = matches;
    final firebaseMatches = FirebaseMatchService();

    // Answers, matches, reports and blocks belong to a Firebase user. Until every
    // screen signs in for real, these stay on the mock while nobody is
    // signed in to Firebase and move to Firestore as soon as someone is.
    void pick(User? user) {
      questionnaire = user == null ? mockQuestionnaire : firebaseQuestionnaire;
      reports = user == null ? mockReports : firebaseReports;
      matches = user == null ? mockMatches : firebaseMatches;
    }

    pick(FirebaseAuth.instance.currentUser);
    FirebaseAuth.instance.authStateChanges().listen(pick);
  }
}
