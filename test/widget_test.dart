import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forui/forui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:app/main.dart';
import 'package:app/src/data/offline_store.dart';
import 'package:app/src/models/user_model.dart';
import 'package:app/src/navigation/app_shell.dart';
import 'package:app/src/navigation/minimal_morphing_bottom_bar.dart';
import 'package:app/src/screens/auth/components/pin_input_boxes.dart';
import 'package:app/src/screens/auth/login_screen.dart';
import 'package:app/src/screens/auth/register_screen.dart';
import 'package:app/src/screens/privacy_policy_screen.dart';
import 'package:app/src/services/auth_service.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    AuthService.instance.setMockUser(null);

    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    String? activeRecordingPath;

    messenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (call) async => Directory.systemTemp.path,
    );

    messenger.setMockMethodCallHandler(
      const MethodChannel('com.llfbandit.record/messages'),
      (call) async {
        switch (call.method) {
          case 'hasPermission':
          case 'isEncoderSupported':
            return true;
          case 'isRecording':
            return activeRecordingPath != null;
          case 'isPaused':
            return false;
          case 'start':
            final args = call.arguments as Map<dynamic, dynamic>?;
            activeRecordingPath = args?['path']?.toString();
            return null;
          case 'stop':
            final path = activeRecordingPath ??
                '${Directory.systemTemp.path}${Platform.pathSeparator}test_audio_note.m4a';
            final file = File(path);
            if (!file.parent.existsSync()) {
              file.parent.createSync(recursive: true);
            }
            file.writeAsBytesSync(const [0, 0, 0, 1]);
            activeRecordingPath = null;
            return path;
          case 'getAmplitude':
            return <String, double>{'current': -12.0, 'max': 0.0};
          default:
            return null;
        }
      },
    );

    final Map<String, MockStreamHandler?> audioEventHandlers = {};
    final Map<String, void Function(Object?)> audioEventEmit = {};

    messenger.setMockMethodCallHandler(
      const MethodChannel('xyz.luan/audioplayers.global'),
      (call) async => null,
    );
    messenger.setMockMethodCallHandler(
      const MethodChannel('xyz.luan/audioplayers'),
      (call) async {
        final args = call.arguments as Map<dynamic, dynamic>?;
        final playerId = args?['playerId']?.toString();
        if (playerId == null) return null;

        if (call.method == 'create') {
          final handler = MockStreamHandler.inline(
            onListen: (arguments, events) {
              audioEventEmit[playerId] = events.success;
            },
            onCancel: (arguments) {
              audioEventEmit.remove(playerId);
            },
          );
          audioEventHandlers[playerId] = handler;
          messenger.setMockStreamHandler(
            EventChannel('xyz.luan/audioplayers/events/$playerId'),
            handler,
          );
        } else if (call.method.startsWith('setSource')) {
          Future<void>.microtask(() {
            final emit = audioEventEmit[playerId];
            emit?.call(<String, dynamic>{'event': 'audio.onPrepared', 'value': true});
            emit?.call(<String, dynamic>{'event': 'audio.onDuration', 'value': 5000});
          });
        } else if (call.method == 'getCurrentPosition') {
          return 1000;
        } else if (call.method == 'getDuration') {
          return 5000;
        } else if (call.method == 'dispose') {
          messenger.setMockStreamHandler(
            EventChannel('xyz.luan/audioplayers/events/$playerId'),
            null,
          );
          audioEventHandlers.remove(playerId);
          audioEventEmit.remove(playerId);
        }
        return null;
      },
    );
  });

  testWidgets('App renders LoginScreen when unauthenticated and opens RegisterScreen', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(const MyApp());
    await tester.pumpAndSettle();

    // Verify LoginScreen is shown with email-only login
    expect(find.byType(LoginScreen), findsOneWidget);
    expect(find.text('Welcome Back!'), findsOneWidget);
    expect(find.byKey(const ValueKey('login_email_field')), findsOneWidget);
    expect(find.byKey(const ValueKey('login_mobile_field')), findsNothing);
    expect(find.text('Mobile'), findsNothing);
    expect(find.text('Sign In'), findsOneWidget);
    expect(find.text('Sign up here'), findsOneWidget);

    // Scroll to and tap "Sign up here"
    await tester.ensureVisible(find.text('Sign up here'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sign up here'));
    await tester.pumpAndSettle();

    // Verify RegisterScreen is pushed
    expect(find.byType(RegisterScreen), findsOneWidget);
    expect(find.text('Create Account'), findsWidgets);
    expect(find.text('Sign Up'), findsOneWidget);
    expect(find.text('Log in here'), findsOneWidget);
  });

  testWidgets('Minimalist morphing bottom navigation renders all 4 tabs and switches views when authenticated', (
    WidgetTester tester,
  ) async {
    // Authenticate a mock user
    AuthService.instance.setMockUser(
      const UserModel(
        id: 'test_user_1',
        name: 'Alex Morgan',
        email: 'alex.morgan@example.com',
        mobile: '9876543210',
      ),
    );

    await tester.pumpWidget(const MyApp());
    await tester.pumpAndSettle();

    // Verify presence of MinimalMorphingBottomBar and AppShell
    expect(find.byType(AppShell), findsOneWidget);
    expect(find.byType(MinimalMorphingBottomBar), findsOneWidget);

    // Default active tab is My Notes (TodosView), its label text is visible
    expect(
      find.descendant(
        of: find.byType(MinimalMorphingBottomBar),
        matching: find.text('My Notes'),
      ),
      findsOneWidget,
    );
    expect(find.byType(TodosView), findsOneWidget);

    // Verify navigation between tabs
    await tester.tap(
      find.descendant(
        of: find.byType(MinimalMorphingBottomBar),
        matching: find.byIcon(AppTab.expenses.icon),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(ExpensesView), findsOneWidget);

    // Switch back to My Notes tab
    await tester.tap(
      find.descendant(
        of: find.byType(MinimalMorphingBottomBar),
        matching: find.byIcon(AppTab.todos.icon),
      ),
    );
    await tester.pumpAndSettle();

    // Verify all four tabs exist by icons (Vault uses lock icon)
    expect(AppTab.vault.icon, FLucideIcons.lock);
    for (final tab in AppTab.values) {
      expect(find.byIcon(tab.icon), findsWidgets);
    }

    // Switch through Expenses, Vault, Profile, and back to My Notes
    for (final tab in [
      AppTab.expenses,
      AppTab.vault,
      AppTab.profile,
      AppTab.todos,
    ]) {
      await tester.tap(find.byIcon(tab.icon).first);
      await tester.pumpAndSettle();

      // Active tab label is shown in the morphing bottom bar and the view is mounted
      expect(
        find.descendant(
          of: find.byType(MinimalMorphingBottomBar),
          matching: find.text(tab.label),
        ),
        findsOneWidget,
      );
    }
  });

  testWidgets('Profile screen displays invite friend, update pin, data & privacy, and back arrow returns to Expenses', (
    WidgetTester tester,
  ) async {
    AuthService.instance.setMockUser(
      const UserModel(
        id: 'test_user_1',
        name: 'Alex Morgan',
        email: 'alex.morgan@example.com',
        mobile: '9876543210',
      ),
    );

    await tester.pumpWidget(const MyApp());
    await tester.pumpAndSettle();

    // Tap Profile tab
    final profileTabFinder = find.descendant(
      of: find.byType(MinimalMorphingBottomBar),
      matching: find.byIcon(AppTab.profile.icon),
    );
    await tester.tap(profileTabFinder);
    await tester.pumpAndSettle();

    // Verify Profile view elements
    expect(find.byType(ProfileView), findsOneWidget);
    expect(find.text('Invite Friends & Family'), findsOneWidget);
    expect(find.text('Share SecureVault with friends'), findsOneWidget);
    expect(find.text('Edit Profile Information'), findsOneWidget);
    expect(find.text('Update Security PIN'), findsOneWidget);
    expect(find.text('Data Storage'), findsNothing); // Removed as requested
    expect(find.text('PRO'), findsNothing); // Removed as requested

    // Test Edit Profile Drawer
    await tester.tap(find.text('Edit Profile Information'));
    await tester.pumpAndSettle();

    // Verify Edit Profile Drawer is open with all fields
    expect(find.text('Edit Profile Details'), findsOneWidget);
    expect(find.text('+91'), findsOneWidget);
    expect(find.byIcon(FLucideIcons.phone), findsOneWidget);
    expect(find.text('Save Profile Changes'), findsOneWidget);
    expect(find.text('Gender'), findsOneWidget);
    // Verify only Email is marked Read-only while Mobile Number is editable
    expect(find.text('Read-only'), findsOneWidget);

    // Verify Edit Profile avatar updates dynamically with gender selection
    expect(find.byKey(const ValueKey('edit_profile_avatar_male')), findsOneWidget);
    await tester.ensureVisible(find.text('Female'));
    await tester.tap(find.text('Female'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('edit_profile_avatar_female')), findsOneWidget);

    // Enter updated name and mobile number and save -> shows confirmation dialog
    await tester.enterText(find.widgetWithText(TextField, 'Alex Morgan'), 'Saif Khan');
    await tester.enterText(find.byKey(const ValueKey('edit_profile_mobile_field')), '9123456789');
    await tester.tap(find.text('Save Profile Changes'));
    await tester.pumpAndSettle();

    expect(find.text('Update Profile?'), findsOneWidget);
    await tester.tap(find.text('Confirm'));
    await tester.pumpAndSettle();
    ScaffoldMessenger.of(tester.element(find.byType(ProfileView))).hideCurrentSnackBar();
    await tester.pumpAndSettle();

    // Verify name and mobile updated
    expect(find.text('Saif Khan'), findsOneWidget);
    expect(AuthService.instance.currentUser?.mobile, '9123456789');

    // Verify Notifications & Alerts section and removed items are hidden
    expect(find.text('Notifications & Alerts'), findsNothing);
    expect(find.text('Daily Expense Reminder'), findsNothing);
    expect(find.text('Biometric Security'), findsNothing);
    expect(find.text('Export Financial Data'), findsNothing);

    // Scroll to and verify Privacy & Security Policy and Sign Out
    await tester.scrollUntilVisible(find.text('Privacy & Security Policy'), 200);
    await tester.pumpAndSettle();
    expect(find.text('Privacy & Security Policy'), findsOneWidget);
    expect(find.text('Sign Out'), findsOneWidget);

    // Tap to open dedicated Privacy & Security Policy Screen
    await tester.tap(find.text('Privacy & Security Policy'));
    await tester.pumpAndSettle();

    // Verify PrivacyPolicyScreen elements
    expect(find.byType(PrivacyPolicyScreen), findsOneWidget);
    expect(find.text('Zero-Knowledge Privacy'), findsOneWidget);
    expect(find.text('1. Client-Side Zero-Knowledge Encryption'), findsOneWidget);
    expect(find.text('AES-256'), findsOneWidget);

    // Tap back button on PrivacyPolicyScreen to return to Profile
    await tester.tap(find.byIcon(FLucideIcons.arrowLeft));
    await tester.pumpAndSettle();
    expect(find.byType(ProfileView), findsOneWidget);

    // Scroll back up and tap "Update Security PIN" to open bottom drawer
    await tester.scrollUntilVisible(find.text('Update Security PIN'), -200);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Update Security PIN'));
    await tester.pumpAndSettle();

    // Verify drawer opens with Save New PIN and PinInputBoxes
    expect(find.text('Save New PIN'), findsOneWidget);
    expect(find.byType(PinInputBoxes), findsWidgets);

    // Dismiss bottom sheet by tapping barrier
    await tester.tapAt(const Offset(20, 20));
    await tester.pumpAndSettle();

    // Verify back arrow in header
    final backArrowFinder = find.byIcon(FLucideIcons.arrowLeft);
    expect(backArrowFinder, findsOneWidget);

    // Tap back arrow to return to default My Notes tab
    await tester.tap(backArrowFinder);
    await tester.pumpAndSettle();

    // Verify My Notes tab is now active (no back arrow, logo shown)
    expect(find.byType(TodosView), findsOneWidget);
    expect(find.byIcon(FLucideIcons.arrowLeft), findsNothing);
    expect(
      find.descendant(
        of: find.byType(MinimalMorphingBottomBar),
        matching: find.text('My Notes'),
      ),
      findsOneWidget,
    );

    // Verify Vault screen header displays the smooth back arrow and returns to My Notes
    final vaultTabFinder = find.descendant(
      of: find.byType(MinimalMorphingBottomBar),
      matching: find.byIcon(AppTab.vault.icon),
    );
    await tester.tap(vaultTabFinder);
    await tester.pumpAndSettle();
    expect(find.byIcon(FLucideIcons.arrowLeft), findsOneWidget);
    await tester.tap(find.byIcon(FLucideIcons.arrowLeft));
    await tester.pumpAndSettle();
    expect(find.byType(TodosView), findsOneWidget);
  });

  testWidgets('Back history walks back through tabs and shows Exit dialog with Don\'t ask again checkbox on root', (
    WidgetTester tester,
  ) async {
    AuthService.instance.setMockUser(
      const UserModel(
        id: 'test_user_1',
        name: 'Alex Morgan',
        email: 'alex.morgan@example.com',
        mobile: '9876543210',
      ),
    );

    await tester.pumpWidget(const MyApp());
    await tester.pumpAndSettle();

    // 1. Navigate: My Notes (default) -> Expenses -> Vault
    expect(find.byType(TodosView), findsOneWidget);

    await tester.tap(
      find.descendant(
        of: find.byType(MinimalMorphingBottomBar),
        matching: find.byIcon(AppTab.expenses.icon),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(ExpensesView), findsOneWidget);

    await tester.tap(
      find.descendant(
        of: find.byType(MinimalMorphingBottomBar),
        matching: find.byIcon(AppTab.vault.icon),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(VaultView), findsOneWidget);

    // 2. Tap back arrow on Vault -> should step back to Expenses
    await tester.tap(find.byIcon(FLucideIcons.arrowLeft));
    await tester.pumpAndSettle();
    expect(find.byType(ExpensesView), findsOneWidget);

    // 3. Pop on Expenses -> should step back to My Notes (root)
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(TodosView), findsOneWidget);

    // 4. Trigger pop on root (My Notes) -> prompts exit confirmation
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();

    // Verify Exit dialog is displayed
    expect(find.text('Exit App?'), findsOneWidget);
    expect(find.text('Are you sure you want to close SecureVault?'), findsOneWidget);
    expect(find.text("Don't ask again"), findsOneWidget);
    expect(find.byType(Checkbox), findsOneWidget);

    // Toggle "Don't ask again"
    await tester.tap(find.text("Don't ask again"));
    await tester.pumpAndSettle();

    // Tap Cancel -> dialog closes, user remains on root (My Notes)
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(find.text('Exit App?'), findsNothing);
    expect(find.byType(TodosView), findsOneWidget);
  });

  testWidgets('VaultView displays categories, filters credentials, toggles password visibility, and creates new category and password', (
    WidgetTester tester,
  ) async {
    AuthService.instance.setMockUser(
      const UserModel(
        id: 'test_user_vault',
        name: 'Saif Khan',
        email: 'saif@example.com',
        mobile: '9988776655',
      ),
    );
    OfflineStore.instance.seedTestData();

    await tester.pumpWidget(const MyApp());
    await tester.pumpAndSettle();

    // Navigate to Vault tab
    await tester.tap(
      find.descendant(
        of: find.byType(MinimalMorphingBottomBar),
        matching: find.byIcon(AppTab.vault.icon),
      ),
    );
    await tester.pumpAndSettle();

    // Verify presence of VaultView & section elements
    expect(find.byType(VaultView), findsOneWidget);
    expect(find.text('Credentials & Passwords'), findsNothing); // Removed as requested
    expect(find.text('Secure Vault'), findsOneWidget);

    // Verify presence of reference credential "Facebook"
    expect(find.text('Facebook'), findsOneWidget);
    expect(find.text('facebook.com'), findsOneWidget);
    expect(find.text('******'), findsWidgets);

    // Toggle password visibility on first credential card
    await tester.tap(find.byIcon(FLucideIcons.eye).first);
    await tester.pumpAndSettle();
    expect(find.byIcon(FLucideIcons.eyeOff), findsWidgets);

    // Filter by 'Financial' category
    await tester.tap(find.text('Financial').first);
    await tester.pumpAndSettle();
    expect(find.text('HDFC NetBanking'), findsOneWidget);
    expect(find.text('Facebook'), findsNothing);

    // Filter back to 'All'
    await tester.tap(find.text('All'));
    await tester.pumpAndSettle();
    expect(find.text('Facebook'), findsOneWidget);

    // Tap Add Category button in the filter strip
    await tester.tap(find.byIcon(FLucideIcons.folderPlus));
    await tester.pumpAndSettle();
    expect(find.text('Add New Category'), findsOneWidget);

    // Enter new category name and save
    await tester.enterText(find.widgetWithText(TextField, 'e.g., Gaming, Streaming, Work'), 'Gaming');
    await tester.tap(find.byIcon(FLucideIcons.gamepad2));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Create Category'));
    await tester.pumpAndSettle();

    // Verify "Gaming" category appears in filter pills
    expect(find.text('Gaming'), findsOneWidget);
    ScaffoldMessenger.of(tester.element(find.byType(VaultView))).hideCurrentSnackBar();
    await tester.pumpAndSettle();

    // Tap Add Password button
    await tester.tap(find.byIcon(FLucideIcons.plus).first);
    await tester.pumpAndSettle();
    expect(find.text('Add New Password'), findsOneWidget);
    expect(find.text('Secure your digital life'), findsOneWidget);

    // Fill in new password details
    await tester.enterText(find.widgetWithText(TextField, 'e.g., Facebook, Gmail, Netflix'), 'Steam Vault');
    await tester.enterText(find.widgetWithText(TextField, 'your.email@example.com'), 'gamer@steam.com');
    await tester.enterText(find.widgetWithText(TextField, 'Enter your password'), 'GamerPass#99');

    // Tap "Save Password"
    await tester.ensureVisible(find.text('Save Password'));
    await tester.tap(find.text('Save Password'));
    await tester.pumpAndSettle();
    ScaffoldMessenger.of(tester.element(find.byType(VaultView))).hideCurrentSnackBar();
    await tester.pumpAndSettle();

    // Verify newly added credential appears in the list
    expect(find.text('Steam Vault'), findsOneWidget);
    expect(find.text('gamer@steam.com'), findsOneWidget);

    // Verify presence of "Details" button and "Edit" button
    expect(find.text('Details'), findsWidgets);
    expect(find.text('Edit'), findsWidgets);

    // Verify notes are shown on credential cards
    expect(find.text('Notes'), findsWidgets);

    // Tap "Details" button on a credential card to open details sheet
    await tester.tap(find.text('Details').at(1));
    await tester.pumpAndSettle();

    // Verify Details sheet opens with website URL and secure storage status (No AES-256)
    expect(find.text('Website URL'), findsOneWidget);
    expect(find.text('Stored securely on device'), findsOneWidget);
    expect(find.text('Edit Password'), findsOneWidget);
    expect(find.text('Done'), findsOneWidget);

    // Close details sheet
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();

    // Tap "Edit" button on a credential card to open edit drawer
    await tester.tap(find.text('Edit').first);
    await tester.pumpAndSettle();
    expect(find.text('Edit Password'), findsOneWidget);
    expect(find.text('Update credential details'), findsOneWidget);
    expect(find.text('Save Changes'), findsOneWidget);

    // Close edit drawer
    await tester.ensureVisible(find.text('Cancel'));
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
  });

  testWidgets('My Notes displays Text, Checklist, and Audio notes, and allows creating a new Text Note', (
    WidgetTester tester,
  ) async {
    AuthService.instance.setMockUser(
      const UserModel(
        id: 'test_user_notes',
        name: 'Saif Khan',
        email: 'saif@notes.com',
        mobile: '9988776655',
      ),
    );
    OfflineStore.instance.seedTestData();

    await tester.pumpWidget(const MyApp());
    await tester.pumpAndSettle();

    // Navigate to My Notes tab
    await tester.tap(
      find.descendant(
        of: find.byType(MinimalMorphingBottomBar),
        matching: find.byIcon(AppTab.todos.icon),
      ),
    );
    await tester.pumpAndSettle();

    // Verify My Notes header & elements
    expect(find.text('My Notes'), findsWidgets);

    // Verify reference checklist "Upi project" and sections
    expect(find.text('Upi project'), findsOneWidget);
    expect(find.text('Live deployment'), findsOneWidget);
    expect(find.text('Make test'), findsOneWidget);

    // Filter by Text
    await tester.tap(find.textContaining('Text (').first);
    await tester.pumpAndSettle();
    expect(find.text('Project Architecture & Ideas'), findsOneWidget);

    // Filter by Audio
    await tester.tap(find.textContaining('Audio (').first);
    await tester.pumpAndSettle();
    expect(find.text('Sprint Planning Voice Memo'), findsOneWidget);

    // Filter back to All
    await tester.tap(find.textContaining('All (').first);
    await tester.pumpAndSettle();

    // Tap Add Note button to toggle speed dial
    await tester.tap(find.text('Add Note'));
    await tester.pumpAndSettle();

    // Verify only 3 options exist: Text, Todo, Audio
    expect(find.text('Text'), findsOneWidget);
    expect(find.text('Todo'), findsOneWidget);
    expect(find.text('Audio'), findsOneWidget);

    // Tap Text option
    await tester.tap(find.text('Text'));
    await tester.pumpAndSettle();

    // Verify Text Note Drawer opened
    expect(find.text('New Text Note'), findsOneWidget);
    expect(find.text('Save Text Note'), findsOneWidget);

    // Fill and save
    await tester.enterText(find.widgetWithText(TextField, 'Enter title (e.g. Ideas, Strategy, Memo)'), 'Meeting Action Items');
    await tester.enterText(find.widgetWithText(TextField, 'Start typing note...'), '1. Update offline sync\n2. Test audio player');
    await tester.ensureVisible(find.text('Save Text Note'));
    await tester.tap(find.text('Save Text Note'));
    await tester.pumpAndSettle();

    // Verify newly created note appears
    expect(find.text('Meeting Action Items'), findsOneWidget);

    // Tap directly on the note card (not just the edit button) to open edit view
    await tester.tap(find.text('Meeting Action Items'));
    await tester.pumpAndSettle();
    expect(find.text('Edit Text Note'), findsOneWidget);
    await tester.tap(find.byIcon(FLucideIcons.arrowLeft));
    await tester.pumpAndSettle();

    // Open Audio Note to test Remove Audio and Mic Record again
    await tester.tap(find.text('Add Note'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Audio'));
    await tester.pumpAndSettle();
    expect(find.text('Tap mic to record audio'), findsOneWidget);
    // Tap mic to record
    await tester.tap(find.byIcon(FLucideIcons.mic).last);
    await tester.pumpAndSettle();
    expect(find.text('Recording audio... Tap to stop'), findsOneWidget);
    // Tap square to stop recording
    await tester.tap(find.byIcon(FLucideIcons.square).last);
    await tester.pumpAndSettle();
    expect(find.text('Remove Audio'), findsOneWidget);
    // Tap Remove Audio
    await tester.tap(find.text('Remove Audio'));
    await tester.pumpAndSettle();
    // Verify mic button shows again to re-record
    expect(find.text('Tap mic to record audio'), findsOneWidget);
    await tester.tap(find.byIcon(FLucideIcons.x).last);
    await tester.pumpAndSettle();
  });

  testWidgets('My Notes allows creating a reference Todo Checklist with sections, time, and tasks', (
    WidgetTester tester,
  ) async {
    AuthService.instance.setMockUser(
      const UserModel(
        id: 'test_user_notes_checklist',
        name: 'Saif Khan',
        email: 'saif@checklist.com',
        mobile: '9988776655',
      ),
    );

    await tester.pumpWidget(const MyApp());
    await tester.pumpAndSettle();

    // Navigate to My Notes tab
    await tester.tap(
      find.descendant(
        of: find.byType(MinimalMorphingBottomBar),
        matching: find.byIcon(AppTab.todos.icon),
      ),
    );
    await tester.pumpAndSettle();

    // Tap Add Note to toggle speed dial
    await tester.tap(find.text('Add Note'));
    await tester.pumpAndSettle();

    // Tap Todo to open Todo Checklist screen
    await tester.tap(find.text('Todo'));
    await tester.pumpAndSettle();

    // Verify fields start blank with action buttons and hints
    expect(find.text('Checklist Title'), findsOneWidget);
    expect(find.text('+ Add Line'), findsWidgets);
    expect(find.text('+ Add New Header'), findsOneWidget);
    expect(find.text('Time'), findsOneWidget);

    // Enter custom title
    await tester.enterText(find.byType(TextField).first, 'Sprint Deliverables');
    await tester.pumpAndSettle();

    // Enter section header and task
    final textFields = find.byType(TextField);
    if (textFields.evaluate().length > 1) {
      await tester.enterText(textFields.at(1), 'Phase 1 Deployment');
      await tester.pumpAndSettle();
    }
    if (textFields.evaluate().length > 2) {
      await tester.enterText(textFields.at(2), 'Deploy to Staging');
      await tester.pumpAndSettle();
    }

    // Tap + Add Line in first section
    await tester.tap(find.text('+ Add Line').first);
    await tester.pumpAndSettle();

    // Tap + Add New Header
    await tester.ensureVisible(find.text('+ Add New Header'));
    await tester.tap(find.text('+ Add New Header'));
    await tester.pumpAndSettle();

    // Save Checklist
    await tester.ensureVisible(find.text('Save Checklist').last);
    await tester.tap(find.text('Save Checklist').last);
    await tester.pumpAndSettle();

    // Verify saved checklist exists on screen
    expect(find.text('Sprint Deliverables'), findsWidgets);
  });

  test('Borrowed expense settlement marks isSettled and excludes from totalBorrowed', () async {
    SharedPreferences.setMockInitialValues({});
    final store = OfflineStore.instance;
    final initialBorrowed = store.totalBorrowed;

    await store.addExpense(
      title: 'Borrowed for laptop',
      amount: 1500.0,
      type: 'Borrowed',
      lenderName: 'Alex',
    );

    expect(store.expenses.isNotEmpty, true);
    final borrowed = store.expenses.first;
    expect(borrowed.isBorrowed, true);
    expect(borrowed.isSettled, false);
    expect(store.totalBorrowed, initialBorrowed + 1500.0);

    // Settle the borrowed expense
    await store.settleBorrowedExpense(id: borrowed.id, settledUsing: 'Google Pay');

    final updated = store.expenses.firstWhere((e) => e.id == borrowed.id);
    expect(updated.isSettled, true);
    expect(updated.payUsing, 'Google Pay');
    expect(updated.status, 'Completed');

    // Total borrowed should now revert back to initialBorrowed because it has been settled
    expect(store.totalBorrowed, initialBorrowed);
  });

  test('Instant local-first login unlocks cached account without waiting for timeout', () async {
    SharedPreferences.setMockInitialValues({});
    final auth = AuthService.instance;
    await auth.logout();

    // Seed cached local credentials as produced by a prior signup/login
    await auth.updatePin(oldPin: '123456', newPin: '123456');
    await auth.updateProfile(
      name: 'Alex Morgan',
      email: 'alex.morgan@example.com',
      mobile: '9876543210',
    );
    expect(auth.isAuthenticated, true);

    await auth.logout();
    expect(auth.isAuthenticated, false);

    final stopwatch = Stopwatch()..start();
    await auth.login(email: 'alex.morgan@example.com', pin: '123456');
    stopwatch.stop();

    expect(auth.isAuthenticated, true);
    expect(auth.currentUser?.email, 'alex.morgan@example.com');
    expect(stopwatch.elapsedMilliseconds < 1000, true);
  });

  testWidgets('Deleting requires valid 6-digit security PIN before removing item', (
    WidgetTester tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final auth = AuthService.instance;
    await auth.updatePin(oldPin: '123456', newPin: '123456');
    auth.setMockUser(
      const UserModel(
        id: 'test_user_delete_pin',
        name: 'Saif Khan',
        email: 'saif@example.com',
        mobile: '9988776655',
      ),
    );
    OfflineStore.instance.seedTestData();

    await tester.pumpWidget(const MyApp());
    await tester.pumpAndSettle();

    // Navigate to Vault tab (uses lock icon)
    await tester.tap(
      find.descendant(
        of: find.byType(MinimalMorphingBottomBar),
        matching: find.byIcon(FLucideIcons.lock),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Facebook'), findsOneWidget);

    // Tap delete icon on first Vault card
    await tester.tap(find.byIcon(FLucideIcons.trash2).first);
    await tester.pumpAndSettle();

    // Verify PIN prompt appears
    expect(find.text('Delete Credential'), findsOneWidget);
    expect(find.text('Enter 6-Digit PIN'), findsOneWidget);

    // Enter wrong PIN -> blocks deletion and shows error
    await tester.enterText(find.byType(TextField).last, '000000');
    await tester.pumpAndSettle();
    expect(find.text('Incorrect 6-digit security PIN'), findsOneWidget);
    expect(find.text('Facebook'), findsOneWidget);

    // Enter correct PIN -> deletes credential
    await tester.enterText(find.byType(TextField).last, '123456');
    await tester.pumpAndSettle();
    expect(find.text('Delete Credential'), findsNothing);
    expect(find.text('Facebook'), findsNothing);
  });

  testWidgets('Audio note records, saves real file, shows in Audio tab, and plays back', (
    WidgetTester tester,
  ) async {
    AuthService.instance.setMockUser(
      const UserModel(
        id: 'test_user_audio',
        name: 'Saif Khan',
        email: 'saif@example.com',
        mobile: '9988776655',
      ),
    );
    OfflineStore.instance.seedTestData();

    await tester.pumpWidget(const MyApp());
    await tester.pumpAndSettle();

    // Open New Audio Note drawer
    await tester.tap(find.text('Add Note'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Audio'));
    await tester.pumpAndSettle();

    // Fill title and transcript
    await tester.enterText(
      find.widgetWithText(TextField, 'Voice Note Title (e.g. Sprint Ideas)'),
      'Standup Summary Memo',
    );
    await tester.enterText(
      find.widgetWithText(TextField, 'Start typing or speaking notes...'),
      'Discussed audio pipeline and offline caching.',
    );

    // Record -> stop -> verify Audio Ready
    await tester.tap(find.byIcon(FLucideIcons.mic).last);
    await tester.pumpAndSettle();
    expect(find.text('Recording audio... Tap to stop'), findsOneWidget);

    await tester.tap(find.byIcon(FLucideIcons.square).last);
    await tester.pumpAndSettle();
    expect(find.textContaining('Audio Ready ('), findsOneWidget);
    expect(find.text('Remove Audio'), findsOneWidget);

    // Save audio note
    await tester.ensureVisible(find.text('Save Audio Note'));
    await tester.tap(find.text('Save Audio Note'));
    await tester.pumpAndSettle();

    // Verify note saved in store with real local file path and shown in Audio tab
    final savedAudioNote = OfflineStore.instance.todos.firstWhere(
      (n) => n.title == 'Standup Summary Memo',
    );
    expect(savedAudioNote.type, 'audio');
    expect(savedAudioNote.audioUri, isNotNull);
    expect(savedAudioNote.audioUri, endsWith('.m4a'));
    expect(File(savedAudioNote.audioUri!).existsSync(), isTrue);

    await tester.tap(find.textContaining('Audio (').first);
    await tester.pumpAndSettle();
    expect(find.text('Standup Summary Memo'), findsOneWidget);

    // Tap Play button on the new audio note card and confirm pause icon appears
    await tester.tap(find.byIcon(FLucideIcons.play).first);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.byIcon(FLucideIcons.pause), findsOneWidget);

    // Pause again cleanly
    await tester.tap(find.byIcon(FLucideIcons.pause).first);
    await tester.pumpAndSettle();
    expect(find.byIcon(FLucideIcons.pause), findsNothing);
  });

  testWidgets('Audio note displays error message when microphone permission is denied', (
    WidgetTester tester,
  ) async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('com.llfbandit.record/messages'),
      (call) async {
        if (call.method == 'hasPermission') return false;
        return null;
      },
    );

    AuthService.instance.setMockUser(
      const UserModel(
        id: 'test_user_audio_denied',
        name: 'Saif Khan',
        email: 'saif@example.com',
        mobile: '9988776655',
      ),
    );
    OfflineStore.instance.seedTestData();

    await tester.pumpWidget(const MyApp());
    await tester.pumpAndSettle();

    await tester.tap(find.text('Add Note'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Audio'));
    await tester.pumpAndSettle();

    await tester.tap(find.byIcon(FLucideIcons.mic).last);
    await tester.pumpAndSettle();

    expect(find.text('Microphone permission is required to record audio notes.'), findsOneWidget);
    expect(find.text('Recording audio... Tap to stop'), findsNothing);
  });

  testWidgets('Deleting an expense updates overall balance card and survives reload/sync', (
    WidgetTester tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final auth = AuthService.instance;
    await auth.updatePin(oldPin: '123456', newPin: '123456');
    auth.setMockUser(
      const UserModel(
        id: 'test_user_exp_delete',
        name: 'Saif Khan',
        email: 'saif@example.com',
        mobile: '9988776655',
      ),
    );

    final store = OfflineStore.instance;
    store.seedTestData();
    // Add an extra synced-looking expense so balance change is distinct
    await store.addExpense(
      title: 'Team Lunch',
      category: 'Food',
      amount: 500.0,
      type: 'Expense',
      date: DateTime(2026, 11, 15),
    );
    final initialNet = store.netBalance;
    final initialTotalExp = store.totalExpenses;
    final initialCount = store.expenses.length;

    await tester.pumpWidget(const MyApp());
    await tester.pumpAndSettle();

    // Switch from My Notes to Expenses tab
    await tester.tap(
      find.descendant(
        of: find.byType(MinimalMorphingBottomBar),
        matching: find.byIcon(FLucideIcons.wallet),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Team Lunch'), findsOneWidget);
    expect(find.text('$initialCount Records \u2022 Overview'), findsOneWidget);
    expect(
      find.text('\u20B9 ${OfflineStore.formatRupees(initialNet).replaceAll('\u20B9', '').trim()}'),
      findsOneWidget,
    );

    // Open Team Lunch transaction details and delete with PIN
    await tester.tap(find.text('Team Lunch'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, '123456');
    await tester.pumpAndSettle();

    // Verify transaction removed & overall card updated immediately
    expect(find.text('Team Lunch'), findsNothing);
    expect(find.text('${initialCount - 1} Records \u2022 Overview'), findsOneWidget);
    expect(store.netBalance, initialNet + 500.0);
    expect(store.totalExpenses, initialTotalExp - 500.0);
    expect(store.expenseStats, isNull);
    expect(
      find.text('\u20B9 ${OfflineStore.formatRupees(initialNet + 500.0).replaceAll('\u20B9', '').trim()}'),
      findsOneWidget,
    );

    // Simulate reload from SharedPreferences -> deleted transaction does NOT return
    await store.loadPersistedExpensesData();
    await tester.pumpAndSettle();
    expect(find.text('Team Lunch'), findsNothing);
    expect(find.text('${initialCount - 1} Records \u2022 Overview'), findsOneWidget);

    // Verify synced item ID stays in pending deletes if server fails (e.g., offline)
    final syncedItem = store.expenses.firstWhere((e) => !e.id.startsWith('local_'));
    await store.deleteExpense(syncedItem.id);
    await store.loadPersistedExpensesData();
    expect(store.expenses.any((e) => e.id == syncedItem.id), isFalse);
  });
}
