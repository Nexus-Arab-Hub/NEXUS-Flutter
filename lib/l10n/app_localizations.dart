import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:intl/intl.dart' as intl;

import 'app_localizations_ar.dart';
import 'app_localizations_en.dart';

// ignore_for_file: type=lint

/// Callers can lookup localized strings with an instance of AppLocalizations
/// returned by `AppLocalizations.of(context)`.
///
/// Applications need to include `AppLocalizations.delegate()` in their app's
/// `localizationDelegates` list, and the locales they support in the app's
/// `supportedLocales` list. For example:
///
/// ```dart
/// import 'l10n/app_localizations.dart';
///
/// return MaterialApp(
///   localizationsDelegates: AppLocalizations.localizationsDelegates,
///   supportedLocales: AppLocalizations.supportedLocales,
///   home: MyApplicationHome(),
/// );
/// ```
///
/// ## Update pubspec.yaml
///
/// Please make sure to update your pubspec.yaml to include the following
/// packages:
///
/// ```yaml
/// dependencies:
///   # Internationalization support.
///   flutter_localizations:
///     sdk: flutter
///   intl: any # Use the pinned version from flutter_localizations
///
///   # Rest of dependencies
/// ```
///
/// ## iOS Applications
///
/// iOS applications define key application metadata, including supported
/// locales, in an Info.plist file that is built into the application bundle.
/// To configure the locales supported by your app, you’ll need to edit this
/// file.
///
/// First, open your project’s ios/Runner.xcworkspace Xcode workspace file.
/// Then, in the Project Navigator, open the Info.plist file under the Runner
/// project’s Runner folder.
///
/// Next, select the Information Property List item, select Add Item from the
/// Editor menu, then select Localizations from the pop-up menu.
///
/// Select and expand the newly-created Localizations item then, for each
/// locale your application supports, add a new item and select the locale
/// you wish to add from the pop-up menu in the Value field. This list should
/// be consistent with the languages listed in the AppLocalizations.supportedLocales
/// property.
abstract class AppLocalizations {
  AppLocalizations(String locale)
    : localeName = intl.Intl.canonicalizedLocale(locale.toString());

  final String localeName;

  static AppLocalizations of(BuildContext context) {
    return Localizations.of<AppLocalizations>(context, AppLocalizations)!;
  }

  static const LocalizationsDelegate<AppLocalizations> delegate =
      _AppLocalizationsDelegate();

  /// A list of this localizations delegate along with the default localizations
  /// delegates.
  ///
  /// Returns a list of localizations delegates containing this delegate along with
  /// GlobalMaterialLocalizations.delegate, GlobalCupertinoLocalizations.delegate,
  /// and GlobalWidgetsLocalizations.delegate.
  ///
  /// Additional delegates can be added by appending to this list in
  /// MaterialApp. This list does not have to be used at all if a custom list
  /// of delegates is preferred or required.
  static const List<LocalizationsDelegate<dynamic>> localizationsDelegates =
      <LocalizationsDelegate<dynamic>>[
        delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
      ];

  /// A list of this localizations delegate's supported locales.
  static const List<Locale> supportedLocales = <Locale>[
    Locale('ar'),
    Locale('en'),
  ];

  /// No description provided for @assistantSessionBusy.
  ///
  /// In en, this message translates to:
  /// **'The server is still processing a request. Wait a moment and retry.'**
  String get assistantSessionBusy;

  /// No description provided for @assistantSessionExpired.
  ///
  /// In en, this message translates to:
  /// **'This server session expired. Retry to start a fresh session.'**
  String get assistantSessionExpired;

  /// No description provided for @assistantChatGuide.
  ///
  /// In en, this message translates to:
  /// **'Ask a question or tap + to attach a file.'**
  String get assistantChatGuide;

  /// No description provided for @assistantPhotos.
  ///
  /// In en, this message translates to:
  /// **'Photos'**
  String get assistantPhotos;

  /// No description provided for @chatInterrupted.
  ///
  /// In en, this message translates to:
  /// **'The reply was interrupted. Try again.'**
  String get chatInterrupted;

  /// No description provided for @qwenKey.
  ///
  /// In en, this message translates to:
  /// **'Phone token'**
  String get qwenKey;

  /// No description provided for @qwenNotice.
  ///
  /// In en, this message translates to:
  /// **'Your phone token is saved in secure storage. Moltaqa receives your prompt and files over HTTPS.'**
  String get qwenNotice;

  /// No description provided for @qwenDenied.
  ///
  /// In en, this message translates to:
  /// **'Access denied. Check your phone token.'**
  String get qwenDenied;

  /// No description provided for @qwenContext.
  ///
  /// In en, this message translates to:
  /// **'Chat mentions are unavailable with this assistant connection.'**
  String get qwenContext;

  /// No description provided for @qwenLimit.
  ///
  /// In en, this message translates to:
  /// **'Shorten the prompt or select fewer chats.'**
  String get qwenLimit;

  /// No description provided for @qwenUse.
  ///
  /// In en, this message translates to:
  /// **'Save token'**
  String get qwenUse;

  /// No description provided for @assistantSending.
  ///
  /// In en, this message translates to:
  /// **'Sending…'**
  String get assistantSending;

  /// No description provided for @assistantReading.
  ///
  /// In en, this message translates to:
  /// **'Reading context…'**
  String get assistantReading;

  /// No description provided for @assistantPreparing.
  ///
  /// In en, this message translates to:
  /// **'Preparing a reply…'**
  String get assistantPreparing;

  /// No description provided for @assistantVision.
  ///
  /// In en, this message translates to:
  /// **'This server has image input disabled. Remove visual attachments or enable vision on the model server.'**
  String get assistantVision;

  /// No description provided for @assistantFileError.
  ///
  /// In en, this message translates to:
  /// **'Choose a supported image, document, or video. Limit uploads to 8 files or frames and 8 MiB.'**
  String get assistantFileError;

  /// No description provided for @assistantFrames.
  ///
  /// In en, this message translates to:
  /// **'Videos share three frames without audio.'**
  String get assistantFrames;

  /// No description provided for @assistantDescribe.
  ///
  /// In en, this message translates to:
  /// **'Describe the attached content.'**
  String get assistantDescribe;

  /// No description provided for @assistantEmptyChat.
  ///
  /// In en, this message translates to:
  /// **'No recent chats'**
  String get assistantEmptyChat;

  /// No description provided for @assistantTitle.
  ///
  /// In en, this message translates to:
  /// **'AI assistant'**
  String get assistantTitle;

  /// No description provided for @assistantWelcome.
  ///
  /// In en, this message translates to:
  /// **'How can I help?'**
  String get assistantWelcome;

  /// No description provided for @assistantGuide.
  ///
  /// In en, this message translates to:
  /// **'Type @ to include a chat or tap + to attach a photo, video, or file.'**
  String get assistantGuide;

  /// No description provided for @assistantMention.
  ///
  /// In en, this message translates to:
  /// **'Mention a chat'**
  String get assistantMention;

  /// No description provided for @assistantPrompt.
  ///
  /// In en, this message translates to:
  /// **'Ask the assistant'**
  String get assistantPrompt;

  /// No description provided for @assistantNew.
  ///
  /// In en, this message translates to:
  /// **'New conversation'**
  String get assistantNew;

  /// No description provided for @assistantUnavailable.
  ///
  /// In en, this message translates to:
  /// **'The assistant is unavailable. Try again later.'**
  String get assistantUnavailable;

  /// No description provided for @assistantLoadError.
  ///
  /// In en, this message translates to:
  /// **'Couldn’t load chats.'**
  String get assistantLoadError;

  /// No description provided for @assistantNoChats.
  ///
  /// In en, this message translates to:
  /// **'No matching chats'**
  String get assistantNoChats;

  /// No description provided for @assistantThinking.
  ///
  /// In en, this message translates to:
  /// **'Thinking…'**
  String get assistantThinking;

  /// No description provided for @assistantSummary.
  ///
  /// In en, this message translates to:
  /// **'Summarize recent messages'**
  String get assistantSummary;

  /// No description provided for @assistantActions.
  ///
  /// In en, this message translates to:
  /// **'List the action items'**
  String get assistantActions;

  /// No description provided for @appTitle.
  ///
  /// In en, this message translates to:
  /// **'Nexus'**
  String get appTitle;

  /// No description provided for @retry.
  ///
  /// In en, this message translates to:
  /// **'Retry'**
  String get retry;

  /// No description provided for @cancel.
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get cancel;

  /// No description provided for @close.
  ///
  /// In en, this message translates to:
  /// **'Close'**
  String get close;

  /// No description provided for @back.
  ///
  /// In en, this message translates to:
  /// **'Back'**
  String get back;

  /// No description provided for @done.
  ///
  /// In en, this message translates to:
  /// **'Done'**
  String get done;

  /// No description provided for @save.
  ///
  /// In en, this message translates to:
  /// **'Save'**
  String get save;

  /// No description provided for @reset.
  ///
  /// In en, this message translates to:
  /// **'Reset'**
  String get reset;

  /// No description provided for @seeAll.
  ///
  /// In en, this message translates to:
  /// **'See all'**
  String get seeAll;

  /// No description provided for @showLess.
  ///
  /// In en, this message translates to:
  /// **'Show less'**
  String get showLess;

  /// No description provided for @showAllCount.
  ///
  /// In en, this message translates to:
  /// **'Show all ({count})'**
  String showAllCount(int count);

  /// No description provided for @somethingWentWrong.
  ///
  /// In en, this message translates to:
  /// **'Something went wrong.'**
  String get somethingWentWrong;

  /// No description provided for @somethingWentWrongTryAgain.
  ///
  /// In en, this message translates to:
  /// **'Something went wrong. Please try again.'**
  String get somethingWentWrongTryAgain;

  /// No description provided for @notifications.
  ///
  /// In en, this message translates to:
  /// **'Notifications'**
  String get notifications;

  /// No description provided for @tabHome.
  ///
  /// In en, this message translates to:
  /// **'Home'**
  String get tabHome;

  /// No description provided for @tabWorkspaces.
  ///
  /// In en, this message translates to:
  /// **'Workspaces'**
  String get tabWorkspaces;

  /// No description provided for @tabChats.
  ///
  /// In en, this message translates to:
  /// **'Chats'**
  String get tabChats;

  /// No description provided for @helloName.
  ///
  /// In en, this message translates to:
  /// **'Hello, {name}'**
  String helloName(String name);

  /// No description provided for @helloNoName.
  ///
  /// In en, this message translates to:
  /// **'Hello!'**
  String get helloNoName;

  /// No description provided for @readyToExcel.
  ///
  /// In en, this message translates to:
  /// **'Ready to excel today?'**
  String get readyToExcel;

  /// No description provided for @allCaughtUp.
  ///
  /// In en, this message translates to:
  /// **'You’re all caught up'**
  String get allCaughtUp;

  /// No description provided for @noDeadlinesNow.
  ///
  /// In en, this message translates to:
  /// **'No deadlines right now. New tasks will show up here.'**
  String get noDeadlinesNow;

  /// Home hero title: open deadlines in the next 7 days.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 deadline due soon} other{{count} deadlines due soon}}'**
  String deadlinesDueSoon(int count);

  /// No description provided for @deadlinesOverdueTitle.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 overdue deadline} other{{count} overdue deadlines}}'**
  String deadlinesOverdueTitle(int count);

  /// No description provided for @deadlinesUpcoming.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 upcoming deadline} other{{count} upcoming deadlines}}'**
  String deadlinesUpcoming(int count);

  /// No description provided for @overdueCount.
  ///
  /// In en, this message translates to:
  /// **'{count} overdue'**
  String overdueCount(int count);

  /// No description provided for @dueSoonCount.
  ///
  /// In en, this message translates to:
  /// **'{count} due soon'**
  String dueSoonCount(int count);

  /// No description provided for @deadlinesCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 deadline} other{{count} deadlines}}'**
  String deadlinesCount(int count);

  /// No description provided for @workspacesCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 workspace} other{{count} workspaces}}'**
  String workspacesCount(int count);

  /// No description provided for @nextTaskSummary.
  ///
  /// In en, this message translates to:
  /// **'Next: {task} · {deadlines} across {workspaces}'**
  String nextTaskSummary(String task, String deadlines, String workspaces);

  /// No description provided for @nextTask.
  ///
  /// In en, this message translates to:
  /// **'Next: {task}'**
  String nextTask(String task);

  /// No description provided for @nextDeadline.
  ///
  /// In en, this message translates to:
  /// **'Next deadline'**
  String get nextDeadline;

  /// No description provided for @yourWorkspaces.
  ///
  /// In en, this message translates to:
  /// **'Your workspaces'**
  String get yourWorkspaces;

  /// No description provided for @noWorkspacesYet.
  ///
  /// In en, this message translates to:
  /// **'No workspaces yet. Join one with a code or create your own.'**
  String get noWorkspacesYet;

  /// No description provided for @upcomingDeadlines.
  ///
  /// In en, this message translates to:
  /// **'Upcoming deadlines'**
  String get upcomingDeadlines;

  /// No description provided for @openTask.
  ///
  /// In en, this message translates to:
  /// **'Open task'**
  String get openTask;

  /// No description provided for @announcements.
  ///
  /// In en, this message translates to:
  /// **'Announcements'**
  String get announcements;

  /// No description provided for @noNewAnnouncements.
  ///
  /// In en, this message translates to:
  /// **'No new announcements right now.'**
  String get noNewAnnouncements;

  /// No description provided for @openAnnouncement.
  ///
  /// In en, this message translates to:
  /// **'Open announcement'**
  String get openAnnouncement;

  /// No description provided for @stageDraft.
  ///
  /// In en, this message translates to:
  /// **'Draft'**
  String get stageDraft;

  /// No description provided for @stagePublished.
  ///
  /// In en, this message translates to:
  /// **'Published'**
  String get stagePublished;

  /// No description provided for @stageClosed.
  ///
  /// In en, this message translates to:
  /// **'Closed'**
  String get stageClosed;

  /// No description provided for @stageTodo.
  ///
  /// In en, this message translates to:
  /// **'To do'**
  String get stageTodo;

  /// No description provided for @stageDueSoon.
  ///
  /// In en, this message translates to:
  /// **'Due soon'**
  String get stageDueSoon;

  /// No description provided for @stageOverdue.
  ///
  /// In en, this message translates to:
  /// **'Overdue'**
  String get stageOverdue;

  /// No description provided for @stageSubmitted.
  ///
  /// In en, this message translates to:
  /// **'Submitted'**
  String get stageSubmitted;

  /// No description provided for @stageGraded.
  ///
  /// In en, this message translates to:
  /// **'Reviewed'**
  String get stageGraded;

  /// No description provided for @stageReturned.
  ///
  /// In en, this message translates to:
  /// **'Returned'**
  String get stageReturned;

  /// No description provided for @timeJustNow.
  ///
  /// In en, this message translates to:
  /// **'Just now'**
  String get timeJustNow;

  /// No description provided for @timeMinutesAgo.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 min ago} other{{count} min ago}}'**
  String timeMinutesAgo(int count);

  /// No description provided for @timeHoursAgo.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 hour ago} other{{count} hours ago}}'**
  String timeHoursAgo(int count);

  /// No description provided for @timeYesterday.
  ///
  /// In en, this message translates to:
  /// **'Yesterday'**
  String get timeYesterday;

  /// No description provided for @timeDaysAgo.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 day ago} other{{count} days ago}}'**
  String timeDaysAgo(int count);

  /// No description provided for @timeHoursLeft.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =0{Less than an hour left} =1{1 hour left} other{{count} hours left}}'**
  String timeHoursLeft(int count);

  /// No description provided for @timeDaysLeft.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 day left} other{{count} days left}}'**
  String timeDaysLeft(int count);

  /// No description provided for @dueOn.
  ///
  /// In en, this message translates to:
  /// **'Due {date}'**
  String dueOn(String date);

  /// No description provided for @pointsCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =0{No points} =1{1 point} other{{count} points}}'**
  String pointsCount(int count);

  /// No description provided for @privacySubtitle.
  ///
  /// In en, this message translates to:
  /// **'Who sees your avatar and email'**
  String get privacySubtitle;

  /// No description provided for @errorSessionExpired.
  ///
  /// In en, this message translates to:
  /// **'Your session has ended. Please sign in again.'**
  String get errorSessionExpired;

  /// No description provided for @errorNoPermission.
  ///
  /// In en, this message translates to:
  /// **'You don’t have permission to do that.'**
  String get errorNoPermission;

  /// No description provided for @errorNotFound.
  ///
  /// In en, this message translates to:
  /// **'We couldn’t find that. It may have been removed.'**
  String get errorNotFound;

  /// No description provided for @errorConflict.
  ///
  /// In en, this message translates to:
  /// **'That already exists or was already done.'**
  String get errorConflict;

  /// No description provided for @errorTryAgainLater.
  ///
  /// In en, this message translates to:
  /// **'The server is busy. Please try again in a moment.'**
  String get errorTryAgainLater;

  /// No description provided for @errorServer.
  ///
  /// In en, this message translates to:
  /// **'The server ran into a problem. Please try again later.'**
  String get errorServer;

  /// No description provided for @errorWrongCode.
  ///
  /// In en, this message translates to:
  /// **'That code isn\'t right. Check it and try again.'**
  String get errorWrongCode;

  /// No description provided for @errorAccountNotFound.
  ///
  /// In en, this message translates to:
  /// **'We couldn\'t find an account with these details.'**
  String get errorAccountNotFound;

  /// No description provided for @errorAccountDeleted.
  ///
  /// In en, this message translates to:
  /// **'This account was deleted. Restore it to sign in again.'**
  String get errorAccountDeleted;

  /// No description provided for @errorInvalidEmailOrPhone.
  ///
  /// In en, this message translates to:
  /// **'Check the email or phone number and try again.'**
  String get errorInvalidEmailOrPhone;

  /// No description provided for @otpRetryInSeconds.
  ///
  /// In en, this message translates to:
  /// **'Too many attempts. You can try again in {count} s.'**
  String otpRetryInSeconds(int count);

  /// No description provided for @otpRetryInMinutes.
  ///
  /// In en, this message translates to:
  /// **'Too many attempts. You can try again in {count} min.'**
  String otpRetryInMinutes(int count);

  /// No description provided for @otpNewCodeSent.
  ///
  /// In en, this message translates to:
  /// **'A new code was sent to {email}.'**
  String otpNewCodeSent(String email);

  /// No description provided for @errorUsernameTaken.
  ///
  /// In en, this message translates to:
  /// **'This username is already taken. Choose another one.'**
  String get errorUsernameTaken;

  /// No description provided for @errorUsernameCharacters.
  ///
  /// In en, this message translates to:
  /// **'A username can only contain English letters, numbers and underscores.'**
  String get errorUsernameCharacters;

  /// No description provided for @errorUsernameTooLong.
  ///
  /// In en, this message translates to:
  /// **'This username is too long. Shorten it and try again.'**
  String get errorUsernameTooLong;

  /// No description provided for @errorDisplayNameTooLong.
  ///
  /// In en, this message translates to:
  /// **'This name is too long. Shorten it and try again.'**
  String get errorDisplayNameTooLong;

  /// No description provided for @errorBioTooLong.
  ///
  /// In en, this message translates to:
  /// **'Your bio is too long. Shorten it and try again.'**
  String get errorBioTooLong;

  /// No description provided for @errorBirthDateFuture.
  ///
  /// In en, this message translates to:
  /// **'The date of birth can\'t be in the future.'**
  String get errorBirthDateFuture;

  /// No description provided for @errorNoChangesToSave.
  ///
  /// In en, this message translates to:
  /// **'There are no changes to save.'**
  String get errorNoChangesToSave;

  /// No description provided for @notificationNewMessage.
  ///
  /// In en, this message translates to:
  /// **'New message'**
  String get notificationNewMessage;

  /// No description provided for @notificationNewMessages.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{New message} other{{count} new messages}}'**
  String notificationNewMessages(int count);

  /// No description provided for @errorNetwork.
  ///
  /// In en, this message translates to:
  /// **'Couldn’t reach the server. Check your connection and try again.'**
  String get errorNetwork;

  /// No description provided for @joinWorkspace.
  ///
  /// In en, this message translates to:
  /// **'Join workspace'**
  String get joinWorkspace;

  /// No description provided for @joinCodeHelp.
  ///
  /// In en, this message translates to:
  /// **'Ask a workspace admin for the code.'**
  String get joinCodeHelp;

  /// No description provided for @joinCodeLabel.
  ///
  /// In en, this message translates to:
  /// **'8-character join code'**
  String get joinCodeLabel;

  /// No description provided for @join.
  ///
  /// In en, this message translates to:
  /// **'Join'**
  String get join;

  /// No description provided for @joinCodeNotFound.
  ///
  /// In en, this message translates to:
  /// **'No workspace uses this code. Check it with the workspace admin.'**
  String get joinCodeNotFound;

  /// No description provided for @joinAlreadyMember.
  ///
  /// In en, this message translates to:
  /// **'You’re already a member of this workspace.'**
  String get joinAlreadyMember;

  /// No description provided for @joinedWorkspace.
  ///
  /// In en, this message translates to:
  /// **'Joined {name}.'**
  String joinedWorkspace(String name);

  /// No description provided for @createWorkspaceFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn’t create the workspace. {reason}'**
  String createWorkspaceFailed(String reason);

  /// No description provided for @createdWorkspace.
  ///
  /// In en, this message translates to:
  /// **'Created {name}.'**
  String createdWorkspace(String name);

  /// No description provided for @errorUploadUnavailable.
  ///
  /// In en, this message translates to:
  /// **'File uploads aren’t available right now. Please try again later.'**
  String get errorUploadUnavailable;

  /// No description provided for @errorUploadFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn’t upload the file. Please try again.'**
  String get errorUploadFailed;

  /// No description provided for @errorDownloadFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn’t open the file. Please try again.'**
  String get errorDownloadFailed;

  /// No description provided for @messageStillSending.
  ///
  /// In en, this message translates to:
  /// **'This message is still being sent. Try again in a moment.'**
  String get messageStillSending;

  /// No description provided for @messageAlreadyDeleted.
  ///
  /// In en, this message translates to:
  /// **'This message was already deleted.'**
  String get messageAlreadyDeleted;

  /// No description provided for @messageCannotDelete.
  ///
  /// In en, this message translates to:
  /// **'This message can no longer be deleted.'**
  String get messageCannotDelete;

  /// No description provided for @couldNotDeleteMessage.
  ///
  /// In en, this message translates to:
  /// **'Couldn’t delete the message.'**
  String get couldNotDeleteMessage;

  /// No description provided for @ok.
  ///
  /// In en, this message translates to:
  /// **'OK'**
  String get ok;

  /// No description provided for @leaveWorkspace.
  ///
  /// In en, this message translates to:
  /// **'Leave workspace'**
  String get leaveWorkspace;

  /// No description provided for @leave.
  ///
  /// In en, this message translates to:
  /// **'Leave'**
  String get leave;

  /// No description provided for @leaveWorkspaceMember.
  ///
  /// In en, this message translates to:
  /// **'You will lose access until you join again with the invite code.'**
  String get leaveWorkspaceMember;

  /// No description provided for @leaveWorkspaceAdmin.
  ///
  /// In en, this message translates to:
  /// **'Another admin will keep running this workspace.'**
  String get leaveWorkspaceAdmin;

  /// No description provided for @promoteAdminFirstTitle.
  ///
  /// In en, this message translates to:
  /// **'Promote an admin first'**
  String get promoteAdminFirstTitle;

  /// No description provided for @promoteAdminFirst.
  ///
  /// In en, this message translates to:
  /// **'You’re the only admin. Make another member an admin from their ⋮ menu, then leave.'**
  String get promoteAdminFirst;

  /// No description provided for @onlyMemberCannotLeave.
  ///
  /// In en, this message translates to:
  /// **'You’re the only member. To close this workspace, delete it from the workspace menu instead.'**
  String get onlyMemberCannotLeave;

  /// No description provided for @attachTitle.
  ///
  /// In en, this message translates to:
  /// **'Attach'**
  String get attachTitle;

  /// No description provided for @attachCamera.
  ///
  /// In en, this message translates to:
  /// **'Camera'**
  String get attachCamera;

  /// No description provided for @attachCameraCaption.
  ///
  /// In en, this message translates to:
  /// **'Take a photo'**
  String get attachCameraCaption;

  /// No description provided for @attachGallery.
  ///
  /// In en, this message translates to:
  /// **'Gallery'**
  String get attachGallery;

  /// No description provided for @attachGalleryCaption.
  ///
  /// In en, this message translates to:
  /// **'Photos and videos'**
  String get attachGalleryCaption;

  /// No description provided for @attachDocument.
  ///
  /// In en, this message translates to:
  /// **'Document'**
  String get attachDocument;

  /// No description provided for @attachDocumentCaption.
  ///
  /// In en, this message translates to:
  /// **'PDF, Office files and more'**
  String get attachDocumentCaption;

  /// No description provided for @couldNotReadFile.
  ///
  /// In en, this message translates to:
  /// **'Couldn’t read the file.'**
  String get couldNotReadFile;

  /// No description provided for @couldNotOpenCamera.
  ///
  /// In en, this message translates to:
  /// **'Couldn’t open the camera.'**
  String get couldNotOpenCamera;

  /// No description provided for @attachFile.
  ///
  /// In en, this message translates to:
  /// **'Attach file'**
  String get attachFile;

  /// No description provided for @unreadMessagesCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =0{No unread messages} =1{1 unread message} other{{count} unread messages}}'**
  String unreadMessagesCount(int count);

  /// No description provided for @tabChatTitle.
  ///
  /// In en, this message translates to:
  /// **'Chat'**
  String get tabChatTitle;

  /// No description provided for @itemsCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =0{No items} =1{1 item} other{{count} items}}'**
  String itemsCount(int count);

  /// No description provided for @searchMatchPosition.
  ///
  /// In en, this message translates to:
  /// **'{index} of {count, plural, =1{1 match} other{{count} matches}}'**
  String searchMatchPosition(int index, int count);

  /// No description provided for @searchMessages.
  ///
  /// In en, this message translates to:
  /// **'Messages'**
  String get searchMessages;

  /// No description provided for @searchLocalEmpty.
  ///
  /// In en, this message translates to:
  /// **'No matches in downloaded messages'**
  String get searchLocalEmpty;

  /// No description provided for @searchNothingFound.
  ///
  /// In en, this message translates to:
  /// **'No results for “{query}”'**
  String searchNothingFound(String query);

  /// No description provided for @searchNothingFoundBody.
  ///
  /// In en, this message translates to:
  /// **'We looked in your chats and in the messages saved on this phone.'**
  String get searchNothingFoundBody;

  /// No description provided for @searchUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Message no longer available'**
  String get searchUnavailable;

  /// No description provided for @searchUnknownSender.
  ///
  /// In en, this message translates to:
  /// **'Unknown sender'**
  String get searchUnknownSender;

  /// No description provided for @searchNoMatches.
  ///
  /// In en, this message translates to:
  /// **'No matching messages'**
  String get searchNoMatches;

  /// No description provided for @commentsCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =0{No comments} =1{1 comment} other{{count} comments}}'**
  String commentsCount(int count);

  /// No description provided for @membersCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 member} other{{count} members}}'**
  String membersCount(int count);

  /// No description provided for @selectedCount.
  ///
  /// In en, this message translates to:
  /// **'{count} selected'**
  String selectedCount(int count);

  /// No description provided for @studentsCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 member} other{{count} members}}'**
  String studentsCount(int count);

  /// No description provided for @instructorsCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 manager} other{{count} managers}}'**
  String instructorsCount(int count);

  /// No description provided for @pendingOfflineCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 message waiting to send} other{{count} messages waiting to send}}'**
  String pendingOfflineCount(int count);

  /// No description provided for @workspacesActiveArchived.
  ///
  /// In en, this message translates to:
  /// **'{active} active · {archived} archived'**
  String workspacesActiveArchived(int active, int archived);

  /// No description provided for @loadingWorkspaces.
  ///
  /// In en, this message translates to:
  /// **'Loading your workspaces…'**
  String get loadingWorkspaces;

  /// No description provided for @dueSoonAndAnnouncements.
  ///
  /// In en, this message translates to:
  /// **'{dueSoon} · {announcements}'**
  String dueSoonAndAnnouncements(String dueSoon, String announcements);

  /// No description provided for @announcementsCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =0{No announcements} =1{1 announcement} other{{count} announcements}}'**
  String announcementsCount(int count);

  /// No description provided for @dueSoonTasksCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =0{Nothing due soon} =1{1 task due soon or overdue} other{{count} tasks due soon or overdue}}'**
  String dueSoonTasksCount(int count);

  /// No description provided for @manageRoles.
  ///
  /// In en, this message translates to:
  /// **'manage roles'**
  String get manageRoles;

  /// No description provided for @moreActions.
  ///
  /// In en, this message translates to:
  /// **'More actions'**
  String get moreActions;

  /// No description provided for @activity.
  ///
  /// In en, this message translates to:
  /// **'Activity'**
  String get activity;

  /// No description provided for @activityIntro.
  ///
  /// In en, this message translates to:
  /// **'Deadlines and announcements from your workspaces.'**
  String get activityIntro;

  /// No description provided for @couldNotLoadNotifications.
  ///
  /// In en, this message translates to:
  /// **'Couldn’t load notifications'**
  String get couldNotLoadNotifications;

  /// No description provided for @notificationsEmpty.
  ///
  /// In en, this message translates to:
  /// **'Upcoming deadlines and new announcements will show up here.'**
  String get notificationsEmpty;

  /// No description provided for @dueSoonSection.
  ///
  /// In en, this message translates to:
  /// **'Due soon & overdue'**
  String get dueSoonSection;

  /// No description provided for @pinned.
  ///
  /// In en, this message translates to:
  /// **'Pinned'**
  String get pinned;

  /// No description provided for @visibilityPublic.
  ///
  /// In en, this message translates to:
  /// **'Public'**
  String get visibilityPublic;

  /// No description provided for @visibilityPrivate.
  ///
  /// In en, this message translates to:
  /// **'Private'**
  String get visibilityPrivate;

  /// No description provided for @todayAt.
  ///
  /// In en, this message translates to:
  /// **'Today · {time}'**
  String todayAt(String time);

  /// No description provided for @stripOverdue.
  ///
  /// In en, this message translates to:
  /// **'The deadline has passed and nothing was submitted.'**
  String get stripOverdue;

  /// No description provided for @stripGraded.
  ///
  /// In en, this message translates to:
  /// **'Reviewed — see the feedback'**
  String get stripGraded;

  /// No description provided for @stripReturned.
  ///
  /// In en, this message translates to:
  /// **'Returned — update your work'**
  String get stripReturned;

  /// No description provided for @stripSubmitted.
  ///
  /// In en, this message translates to:
  /// **'Submitted — awaiting feedback'**
  String get stripSubmitted;

  /// No description provided for @stripNotSubmitted.
  ///
  /// In en, this message translates to:
  /// **'Not submitted yet'**
  String get stripNotSubmitted;

  /// No description provided for @tabAllTasks.
  ///
  /// In en, this message translates to:
  /// **'All tasks'**
  String get tabAllTasks;

  /// No description provided for @editTask.
  ///
  /// In en, this message translates to:
  /// **'Edit task'**
  String get editTask;

  /// No description provided for @editTaskCaption.
  ///
  /// In en, this message translates to:
  /// **'Title, deadline, points, visibility, files'**
  String get editTaskCaption;

  /// No description provided for @publishTask.
  ///
  /// In en, this message translates to:
  /// **'Publish'**
  String get publishTask;

  /// No description provided for @publishTaskCaption.
  ///
  /// In en, this message translates to:
  /// **'Members can see it and submit work'**
  String get publishTaskCaption;

  /// No description provided for @viewSubmissions.
  ///
  /// In en, this message translates to:
  /// **'View submissions'**
  String get viewSubmissions;

  /// No description provided for @viewSubmissionsCaption.
  ///
  /// In en, this message translates to:
  /// **'Review work and send it back'**
  String get viewSubmissionsCaption;

  /// No description provided for @deleteTask.
  ///
  /// In en, this message translates to:
  /// **'Delete task'**
  String get deleteTask;

  /// No description provided for @deleteTaskCaption.
  ///
  /// In en, this message translates to:
  /// **'The task and its comments will be removed'**
  String get deleteTaskCaption;

  /// No description provided for @statDraft.
  ///
  /// In en, this message translates to:
  /// **'Draft'**
  String get statDraft;

  /// No description provided for @statPublished.
  ///
  /// In en, this message translates to:
  /// **'Published'**
  String get statPublished;

  /// No description provided for @statToDo.
  ///
  /// In en, this message translates to:
  /// **'To do'**
  String get statToDo;

  /// No description provided for @statCompleted.
  ///
  /// In en, this message translates to:
  /// **'Completed'**
  String get statCompleted;

  /// No description provided for @openTasksCount.
  ///
  /// In en, this message translates to:
  /// **'{count} open'**
  String openTasksCount(int count);

  /// No description provided for @tasksAndAssignments.
  ///
  /// In en, this message translates to:
  /// **'Tasks & Assignments'**
  String get tasksAndAssignments;

  /// No description provided for @manageDeadlines.
  ///
  /// In en, this message translates to:
  /// **'Manage deadlines and tasks'**
  String get manageDeadlines;

  /// No description provided for @postUpdates.
  ///
  /// In en, this message translates to:
  /// **'Post updates for members'**
  String get postUpdates;

  /// No description provided for @recentUpdates.
  ///
  /// In en, this message translates to:
  /// **'Recent updates from your managers'**
  String get recentUpdates;

  /// No description provided for @members.
  ///
  /// In en, this message translates to:
  /// **'Members'**
  String get members;

  /// No description provided for @explore.
  ///
  /// In en, this message translates to:
  /// **'Explore'**
  String get explore;

  /// No description provided for @workspaceOverview.
  ///
  /// In en, this message translates to:
  /// **'Workspace overview'**
  String get workspaceOverview;

  /// No description provided for @toDoCount.
  ///
  /// In en, this message translates to:
  /// **'{count} to do'**
  String toDoCount(int count);

  /// No description provided for @viewDeadlinesSubmit.
  ///
  /// In en, this message translates to:
  /// **'View deadlines and submit work'**
  String get viewDeadlinesSubmit;

  /// No description provided for @subTabAll.
  ///
  /// In en, this message translates to:
  /// **'All'**
  String get subTabAll;

  /// No description provided for @subTabGraded.
  ///
  /// In en, this message translates to:
  /// **'Reviewed'**
  String get subTabGraded;

  /// No description provided for @subTabNotGraded.
  ///
  /// In en, this message translates to:
  /// **'To review'**
  String get subTabNotGraded;

  /// No description provided for @subTabNotSubmitted.
  ///
  /// In en, this message translates to:
  /// **'Missing'**
  String get subTabNotSubmitted;

  /// No description provided for @subStatSubmitted.
  ///
  /// In en, this message translates to:
  /// **'Submitted'**
  String get subStatSubmitted;

  /// No description provided for @subStatGraded.
  ///
  /// In en, this message translates to:
  /// **'Reviewed'**
  String get subStatGraded;

  /// No description provided for @subStatTotalSubmissions.
  ///
  /// In en, this message translates to:
  /// **'Submissions'**
  String get subStatTotalSubmissions;

  /// No description provided for @subRingSubmitted.
  ///
  /// In en, this message translates to:
  /// **'submitted'**
  String get subRingSubmitted;

  /// No description provided for @subRingGraded.
  ///
  /// In en, this message translates to:
  /// **'reviewed'**
  String get subRingGraded;

  /// No description provided for @subOfStudents.
  ///
  /// In en, this message translates to:
  /// **'{submitted} of {students}'**
  String subOfStudents(int submitted, int students);

  /// No description provided for @subNoneNotSubmitted.
  ///
  /// In en, this message translates to:
  /// **'Everyone has submitted'**
  String get subNoneNotSubmitted;

  /// No description provided for @subNoneNotSubmittedBody.
  ///
  /// In en, this message translates to:
  /// **'Every member of this workspace handed in this task.'**
  String get subNoneNotSubmittedBody;

  /// No description provided for @subMembersUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Couldn’t load the member list, so members who haven’t submitted aren’t shown.'**
  String get subMembersUnavailable;

  /// No description provided for @subNoGraded.
  ///
  /// In en, this message translates to:
  /// **'No reviewed submissions'**
  String get subNoGraded;

  /// No description provided for @subNoGradedBody.
  ///
  /// In en, this message translates to:
  /// **'Submissions you review will appear here.'**
  String get subNoGradedBody;

  /// No description provided for @subNoUngraded.
  ///
  /// In en, this message translates to:
  /// **'Nothing left to review'**
  String get subNoUngraded;

  /// No description provided for @subNoUngradedBody.
  ///
  /// In en, this message translates to:
  /// **'All submissions have been reviewed.'**
  String get subNoUngradedBody;

  /// No description provided for @subNoneYet.
  ///
  /// In en, this message translates to:
  /// **'No submissions yet'**
  String get subNoneYet;

  /// No description provided for @subNoneYetBody.
  ///
  /// In en, this message translates to:
  /// **'Members’ submissions will appear here once they’ve been submitted.'**
  String get subNoneYetBody;

  /// No description provided for @couldNotLoadSubmissions.
  ///
  /// In en, this message translates to:
  /// **'Couldn’t load submissions'**
  String get couldNotLoadSubmissions;

  /// No description provided for @submissionManagement.
  ///
  /// In en, this message translates to:
  /// **'Submission management'**
  String get submissionManagement;

  /// No description provided for @errorFileTooLarge.
  ///
  /// In en, this message translates to:
  /// **'This file is too large to upload.'**
  String get errorFileTooLarge;

  /// No description provided for @yourSessionHasExpiredPleaseLog.
  ///
  /// In en, this message translates to:
  /// **'Your session has expired. Please log in again.'**
  String get yourSessionHasExpiredPleaseLog;

  /// No description provided for @noWorkspacesFound.
  ///
  /// In en, this message translates to:
  /// **'No workspaces found'**
  String get noWorkspacesFound;

  /// No description provided for @joinOneWithACodeOr.
  ///
  /// In en, this message translates to:
  /// **'Join one with a code or create your own.'**
  String get joinOneWithACodeOr;

  /// No description provided for @addAWorkspace.
  ///
  /// In en, this message translates to:
  /// **'Add a workspace'**
  String get addAWorkspace;

  /// No description provided for @enterACodeFromYourInstructor.
  ///
  /// In en, this message translates to:
  /// **'Enter a code from a workspace admin'**
  String get enterACodeFromYourInstructor;

  /// No description provided for @create.
  ///
  /// In en, this message translates to:
  /// **'Create'**
  String get create;

  /// No description provided for @startANewWorkspaceAndInvite.
  ///
  /// In en, this message translates to:
  /// **'Start a new workspace and invite others'**
  String get startANewWorkspaceAndInvite;

  /// No description provided for @couldNotRefreshWorkspaces.
  ///
  /// In en, this message translates to:
  /// **'Could not refresh workspaces'**
  String get couldNotRefreshWorkspaces;

  /// No description provided for @joinOrCreateAWorkspace.
  ///
  /// In en, this message translates to:
  /// **'Join or create a workspace'**
  String get joinOrCreateAWorkspace;

  /// No description provided for @noConversationsFound.
  ///
  /// In en, this message translates to:
  /// **'No conversations found.'**
  String get noConversationsFound;

  /// No description provided for @tryAnotherNameOrStartA.
  ///
  /// In en, this message translates to:
  /// **'Try another name or start a new chat.'**
  String get tryAnotherNameOrStartA;

  /// No description provided for @youReOfflineShowingSavedChats.
  ///
  /// In en, this message translates to:
  /// **'You’re offline. Showing saved chats.'**
  String get youReOfflineShowingSavedChats;

  /// No description provided for @couldNotLoadChats.
  ///
  /// In en, this message translates to:
  /// **'Could not load chats'**
  String get couldNotLoadChats;

  /// No description provided for @newConversation.
  ///
  /// In en, this message translates to:
  /// **'New Conversation'**
  String get newConversation;

  /// No description provided for @searchConversations.
  ///
  /// In en, this message translates to:
  /// **'Search conversations...'**
  String get searchConversations;

  /// No description provided for @filter.
  ///
  /// In en, this message translates to:
  /// **'Filter'**
  String get filter;

  /// No description provided for @profile.
  ///
  /// In en, this message translates to:
  /// **'Profile'**
  String get profile;

  /// No description provided for @couldNotLoadYourProfile.
  ///
  /// In en, this message translates to:
  /// **'Could not load your profile'**
  String get couldNotLoadYourProfile;

  /// No description provided for @logOut.
  ///
  /// In en, this message translates to:
  /// **'Log out'**
  String get logOut;

  /// No description provided for @areYouSureYouWantTo.
  ///
  /// In en, this message translates to:
  /// **'Are you sure you want to log out?'**
  String get areYouSureYouWantTo;

  /// No description provided for @editProfile.
  ///
  /// In en, this message translates to:
  /// **'Edit profile'**
  String get editProfile;

  /// No description provided for @friends.
  ///
  /// In en, this message translates to:
  /// **'Friends'**
  String get friends;

  /// No description provided for @followers.
  ///
  /// In en, this message translates to:
  /// **'Followers'**
  String get followers;

  /// No description provided for @following.
  ///
  /// In en, this message translates to:
  /// **'Following'**
  String get following;

  /// No description provided for @posts.
  ///
  /// In en, this message translates to:
  /// **'Posts'**
  String get posts;

  /// No description provided for @privacyVisibility.
  ///
  /// In en, this message translates to:
  /// **'Privacy & Visibility'**
  String get privacyVisibility;

  /// No description provided for @logOut2.
  ///
  /// In en, this message translates to:
  /// **'Log Out'**
  String get logOut2;

  /// No description provided for @youCanSignBackInAny.
  ///
  /// In en, this message translates to:
  /// **'You can sign back in any time'**
  String get youCanSignBackInAny;

  /// No description provided for @editProfile2.
  ///
  /// In en, this message translates to:
  /// **'Edit Profile'**
  String get editProfile2;

  /// No description provided for @deactivateAccount.
  ///
  /// In en, this message translates to:
  /// **'Deactivate Account'**
  String get deactivateAccount;

  /// No description provided for @deactivate.
  ///
  /// In en, this message translates to:
  /// **'Deactivate'**
  String get deactivate;

  /// No description provided for @changeProfilePhoto.
  ///
  /// In en, this message translates to:
  /// **'Change profile photo'**
  String get changeProfilePhoto;

  /// No description provided for @displayName.
  ///
  /// In en, this message translates to:
  /// **'Display Name'**
  String get displayName;

  /// No description provided for @yourName.
  ///
  /// In en, this message translates to:
  /// **'Your name'**
  String get yourName;

  /// No description provided for @username.
  ///
  /// In en, this message translates to:
  /// **'Username'**
  String get username;

  /// No description provided for @username2.
  ///
  /// In en, this message translates to:
  /// **'username'**
  String get username2;

  /// No description provided for @bio.
  ///
  /// In en, this message translates to:
  /// **'Bio'**
  String get bio;

  /// No description provided for @tellPeopleALittleAboutYourself.
  ///
  /// In en, this message translates to:
  /// **'Tell people a little about yourself'**
  String get tellPeopleALittleAboutYourself;

  /// No description provided for @dateOfBirth.
  ///
  /// In en, this message translates to:
  /// **'Date of Birth'**
  String get dateOfBirth;

  /// No description provided for @couldNotLoadYourProfile2.
  ///
  /// In en, this message translates to:
  /// **'Could not load your profile.'**
  String get couldNotLoadYourProfile2;

  /// No description provided for @profilePhotoUpdated.
  ///
  /// In en, this message translates to:
  /// **'Profile photo updated.'**
  String get profilePhotoUpdated;

  /// No description provided for @couldNotOpenThisPhoto.
  ///
  /// In en, this message translates to:
  /// **'Could not open this photo.'**
  String get couldNotOpenThisPhoto;

  /// No description provided for @displayNameCannotBeEmpty.
  ///
  /// In en, this message translates to:
  /// **'Display name cannot be empty.'**
  String get displayNameCannotBeEmpty;

  /// No description provided for @usernameCannotBeEmpty.
  ///
  /// In en, this message translates to:
  /// **'Username cannot be empty.'**
  String get usernameCannotBeEmpty;

  /// No description provided for @bioCannotBeLongerThan150.
  ///
  /// In en, this message translates to:
  /// **'Bio cannot be longer than 150 characters.'**
  String get bioCannotBeLongerThan150;

  /// No description provided for @profileSavedSuccessfully.
  ///
  /// In en, this message translates to:
  /// **'Profile saved successfully.'**
  String get profileSavedSuccessfully;

  /// No description provided for @couldNotSaveYourProfile.
  ///
  /// In en, this message translates to:
  /// **'Could not save your profile.'**
  String get couldNotSaveYourProfile;

  /// No description provided for @couldNotDetermineYourAccountContact.
  ///
  /// In en, this message translates to:
  /// **'Could not determine your account contact info. Please try again.'**
  String get couldNotDetermineYourAccountContact;

  /// No description provided for @couldNotStartAccountDeactivation.
  ///
  /// In en, this message translates to:
  /// **'Could not start account deactivation.'**
  String get couldNotStartAccountDeactivation;

  /// No description provided for @accountActions.
  ///
  /// In en, this message translates to:
  /// **'Account Actions'**
  String get accountActions;

  /// No description provided for @privacyVisibility2.
  ///
  /// In en, this message translates to:
  /// **'Privacy & visibility'**
  String get privacyVisibility2;

  /// No description provided for @couldNotLoadPrivacySettings.
  ///
  /// In en, this message translates to:
  /// **'Could not load privacy settings'**
  String get couldNotLoadPrivacySettings;

  /// No description provided for @yourDigitalFootprint.
  ///
  /// In en, this message translates to:
  /// **'Your digital footprint'**
  String get yourDigitalFootprint;

  /// No description provided for @chooseWhoCanSeeThisInformation.
  ///
  /// In en, this message translates to:
  /// **'Choose who can see this information.'**
  String get chooseWhoCanSeeThisInformation;

  /// No description provided for @profileAvatar.
  ///
  /// In en, this message translates to:
  /// **'Profile avatar'**
  String get profileAvatar;

  /// No description provided for @phoneNumber.
  ///
  /// In en, this message translates to:
  /// **'Phone number'**
  String get phoneNumber;

  /// No description provided for @emailAddress.
  ///
  /// In en, this message translates to:
  /// **'Email address'**
  String get emailAddress;

  /// No description provided for @readReceipts.
  ///
  /// In en, this message translates to:
  /// **'Read receipts'**
  String get readReceipts;

  /// No description provided for @discoverability.
  ///
  /// In en, this message translates to:
  /// **'Discoverability'**
  String get discoverability;

  /// No description provided for @allowUsersToFindYouBy.
  ///
  /// In en, this message translates to:
  /// **'Allow users to find you by searching your @username.'**
  String get allowUsersToFindYouBy;

  /// No description provided for @couldNotSaveThisSetting.
  ///
  /// In en, this message translates to:
  /// **'Could not save this setting.'**
  String get couldNotSaveThisSetting;

  /// No description provided for @profileVisibility.
  ///
  /// In en, this message translates to:
  /// **'Profile visibility'**
  String get profileVisibility;

  /// No description provided for @interactions.
  ///
  /// In en, this message translates to:
  /// **'Interactions'**
  String get interactions;

  /// No description provided for @recordingVoiceMessage.
  ///
  /// In en, this message translates to:
  /// **'Recording voice message...'**
  String get recordingVoiceMessage;

  /// No description provided for @retryAll.
  ///
  /// In en, this message translates to:
  /// **'Retry all'**
  String get retryAll;

  /// No description provided for @stickers.
  ///
  /// In en, this message translates to:
  /// **'Stickers'**
  String get stickers;

  /// No description provided for @message.
  ///
  /// In en, this message translates to:
  /// **'Message'**
  String get message;

  /// No description provided for @cancelRecording.
  ///
  /// In en, this message translates to:
  /// **'Cancel recording'**
  String get cancelRecording;

  /// No description provided for @sendVoiceMessage.
  ///
  /// In en, this message translates to:
  /// **'Send voice message'**
  String get sendVoiceMessage;

  /// No description provided for @playbackSpeed.
  ///
  /// In en, this message translates to:
  /// **'Playback speed: {speed}'**
  String playbackSpeed(String speed);

  /// No description provided for @pauseRecording.
  ///
  /// In en, this message translates to:
  /// **'Pause recording'**
  String get pauseRecording;

  /// No description provided for @continueRecording.
  ///
  /// In en, this message translates to:
  /// **'Continue recording'**
  String get continueRecording;

  /// No description provided for @recordingPausedAndSaved.
  ///
  /// In en, this message translates to:
  /// **'The recording was paused and saved.'**
  String get recordingPausedAndSaved;

  /// No description provided for @cannotRecordDuringCall.
  ///
  /// In en, this message translates to:
  /// **'You can’t record during a call.'**
  String get cannotRecordDuringCall;

  /// No description provided for @cancelReply.
  ///
  /// In en, this message translates to:
  /// **'Cancel reply'**
  String get cancelReply;

  /// No description provided for @couldNotOpenTheCoverImage.
  ///
  /// In en, this message translates to:
  /// **'Could not open the cover image.'**
  String get couldNotOpenTheCoverImage;

  /// No description provided for @createWorkspace.
  ///
  /// In en, this message translates to:
  /// **'Create workspace'**
  String get createWorkspace;

  /// No description provided for @aSpaceForYourCourseClub.
  ///
  /// In en, this message translates to:
  /// **'A space for your team, project or department.'**
  String get aSpaceForYourCourseClub;

  /// No description provided for @tapToUploadCover.
  ///
  /// In en, this message translates to:
  /// **'Tap to upload cover'**
  String get tapToUploadCover;

  /// No description provided for @eGAdvancedPhysics101.
  ///
  /// In en, this message translates to:
  /// **'e.g. Marketing team'**
  String get eGAdvancedPhysics101;

  /// No description provided for @whatIsThisWorkspaceFor.
  ///
  /// In en, this message translates to:
  /// **'What is this workspace for?'**
  String get whatIsThisWorkspaceFor;

  /// No description provided for @workspaceName.
  ///
  /// In en, this message translates to:
  /// **'Workspace name'**
  String get workspaceName;

  /// No description provided for @description.
  ///
  /// In en, this message translates to:
  /// **'Description'**
  String get description;

  /// No description provided for @coverImage.
  ///
  /// In en, this message translates to:
  /// **'Cover image'**
  String get coverImage;

  /// No description provided for @cropProfilePhoto.
  ///
  /// In en, this message translates to:
  /// **'Crop profile photo'**
  String get cropProfilePhoto;

  /// No description provided for @dragToMovePinchToZoom.
  ///
  /// In en, this message translates to:
  /// **'Drag to move · Pinch to zoom'**
  String get dragToMovePinchToZoom;

  /// No description provided for @unreadMessagesHint.
  ///
  /// In en, this message translates to:
  /// **'Unread messages'**
  String get unreadMessagesHint;

  /// No description provided for @recentAnnouncements.
  ///
  /// In en, this message translates to:
  /// **'Recent announcements'**
  String get recentAnnouncements;

  /// No description provided for @addComment.
  ///
  /// In en, this message translates to:
  /// **'Add comment'**
  String get addComment;

  /// No description provided for @noCommentsYet.
  ///
  /// In en, this message translates to:
  /// **'No comments yet'**
  String get noCommentsYet;

  /// No description provided for @beTheFirstToStartThe.
  ///
  /// In en, this message translates to:
  /// **'Be the first to start the conversation.'**
  String get beTheFirstToStartThe;

  /// No description provided for @deleteAnnouncement.
  ///
  /// In en, this message translates to:
  /// **'Delete Announcement?'**
  String get deleteAnnouncement;

  /// No description provided for @createAnnouncement.
  ///
  /// In en, this message translates to:
  /// **'Create announcement'**
  String get createAnnouncement;

  /// No description provided for @couldNotLoadAnnouncements.
  ///
  /// In en, this message translates to:
  /// **'Could not load announcements'**
  String get couldNotLoadAnnouncements;

  /// No description provided for @noAnnouncementsYet.
  ///
  /// In en, this message translates to:
  /// **'No announcements yet'**
  String get noAnnouncementsYet;

  /// No description provided for @updatesFromYourInstructorsWillAppear.
  ///
  /// In en, this message translates to:
  /// **'Updates from your managers will appear here.'**
  String get updatesFromYourInstructorsWillAppear;

  /// No description provided for @loadMore.
  ///
  /// In en, this message translates to:
  /// **'Load more'**
  String get loadMore;

  /// No description provided for @edit.
  ///
  /// In en, this message translates to:
  /// **'Edit'**
  String get edit;

  /// No description provided for @pin.
  ///
  /// In en, this message translates to:
  /// **'Pin'**
  String get pin;

  /// No description provided for @delete.
  ///
  /// In en, this message translates to:
  /// **'Delete'**
  String get delete;

  /// No description provided for @deleteComment.
  ///
  /// In en, this message translates to:
  /// **'Delete Comment?'**
  String get deleteComment;

  /// No description provided for @thisActionCannotBeUndone.
  ///
  /// In en, this message translates to:
  /// **'This action cannot be undone.'**
  String get thisActionCannotBeUndone;

  /// No description provided for @addAComment.
  ///
  /// In en, this message translates to:
  /// **'Add a comment'**
  String get addAComment;

  /// No description provided for @couldNotGetADownloadUrl.
  ///
  /// In en, this message translates to:
  /// **'Couldn’t prepare the download link.'**
  String get couldNotGetADownloadUrl;

  /// No description provided for @couldNotOpenTheFile.
  ///
  /// In en, this message translates to:
  /// **'Could not open the file.'**
  String get couldNotOpenTheFile;

  /// No description provided for @noAppToOpenFile.
  ///
  /// In en, this message translates to:
  /// **'No app on this phone can open this file.'**
  String get noAppToOpenFile;

  /// No description provided for @announcementPosted.
  ///
  /// In en, this message translates to:
  /// **'Announcement posted.'**
  String get announcementPosted;

  /// No description provided for @couldNotPostTheAnnouncement.
  ///
  /// In en, this message translates to:
  /// **'Could not post the announcement.'**
  String get couldNotPostTheAnnouncement;

  /// No description provided for @announcementUpdated.
  ///
  /// In en, this message translates to:
  /// **'Announcement updated.'**
  String get announcementUpdated;

  /// No description provided for @couldNotUpdateTheAnnouncement.
  ///
  /// In en, this message translates to:
  /// **'Could not update the announcement.'**
  String get couldNotUpdateTheAnnouncement;

  /// No description provided for @learnShareGrowTogether.
  ///
  /// In en, this message translates to:
  /// **'Talk · Plan · Work together'**
  String get learnShareGrowTogether;

  /// No description provided for @gettingThingsReady.
  ///
  /// In en, this message translates to:
  /// **'Getting things ready…'**
  String get gettingThingsReady;

  /// No description provided for @searchConversation.
  ///
  /// In en, this message translates to:
  /// **'Search conversation'**
  String get searchConversation;

  /// No description provided for @copyText.
  ///
  /// In en, this message translates to:
  /// **'Copy text'**
  String get copyText;

  /// No description provided for @readMore.
  ///
  /// In en, this message translates to:
  /// **'Read more'**
  String get readMore;

  /// No description provided for @openAttachment.
  ///
  /// In en, this message translates to:
  /// **'Open attachment'**
  String get openAttachment;

  /// No description provided for @makeSticker.
  ///
  /// In en, this message translates to:
  /// **'Make sticker'**
  String get makeSticker;

  /// No description provided for @retrySend.
  ///
  /// In en, this message translates to:
  /// **'Retry send'**
  String get retrySend;

  /// No description provided for @reply.
  ///
  /// In en, this message translates to:
  /// **'Reply'**
  String get reply;

  /// No description provided for @deleteMessage.
  ///
  /// In en, this message translates to:
  /// **'Delete message'**
  String get deleteMessage;

  /// No description provided for @moreMessageActions.
  ///
  /// In en, this message translates to:
  /// **'More message actions'**
  String get moreMessageActions;

  /// No description provided for @couldNotLoadMessages.
  ///
  /// In en, this message translates to:
  /// **'Could not load messages'**
  String get couldNotLoadMessages;

  /// No description provided for @jumpToLatest.
  ///
  /// In en, this message translates to:
  /// **'Jump to latest'**
  String get jumpToLatest;

  /// No description provided for @onlySentMessagesCanBeDeleted.
  ///
  /// In en, this message translates to:
  /// **'Only messages that were sent can be deleted for you.'**
  String get onlySentMessagesCanBeDeleted;

  /// No description provided for @couldNotDeleteTheMessage.
  ///
  /// In en, this message translates to:
  /// **'Could not delete the message.'**
  String get couldNotDeleteTheMessage;

  /// No description provided for @originalMessageIsNotAvailable.
  ///
  /// In en, this message translates to:
  /// **'Original message is not available.'**
  String get originalMessageIsNotAvailable;

  /// No description provided for @originalMessageIsNotAvailableIn.
  ///
  /// In en, this message translates to:
  /// **'Original message is not available in this chat.'**
  String get originalMessageIsNotAvailableIn;

  /// No description provided for @couldNotSendTheSticker.
  ///
  /// In en, this message translates to:
  /// **'Could not send the sticker.'**
  String get couldNotSendTheSticker;

  /// No description provided for @openThePhotoFirstThenTry.
  ///
  /// In en, this message translates to:
  /// **'Open the photo first, then try again.'**
  String get openThePhotoFirstThenTry;

  /// No description provided for @savedToMyStickers.
  ///
  /// In en, this message translates to:
  /// **'Saved to My stickers.'**
  String get savedToMyStickers;

  /// No description provided for @theStickerIsStillLoadingTry.
  ///
  /// In en, this message translates to:
  /// **'The sticker is still loading, try again.'**
  String get theStickerIsStillLoadingTry;

  /// No description provided for @couldNotUpdateFavourites.
  ///
  /// In en, this message translates to:
  /// **'Could not update favourites.'**
  String get couldNotUpdateFavourites;

  /// No description provided for @couldNotReadTheFile.
  ///
  /// In en, this message translates to:
  /// **'Could not read the file.'**
  String get couldNotReadTheFile;

  /// No description provided for @loadingVideo.
  ///
  /// In en, this message translates to:
  /// **'Loading video...'**
  String get loadingVideo;

  /// No description provided for @videoIsNotAvailableYet.
  ///
  /// In en, this message translates to:
  /// **'Video is not available yet.'**
  String get videoIsNotAvailableYet;

  /// No description provided for @microphonePermissionIsRequiredToRecord.
  ///
  /// In en, this message translates to:
  /// **'Microphone permission is required to record voice.'**
  String get microphonePermissionIsRequiredToRecord;

  /// No description provided for @couldNotStartVoiceRecording.
  ///
  /// In en, this message translates to:
  /// **'Could not start voice recording.'**
  String get couldNotStartVoiceRecording;

  /// No description provided for @couldNotFinishVoiceRecording.
  ///
  /// In en, this message translates to:
  /// **'Could not finish voice recording.'**
  String get couldNotFinishVoiceRecording;

  /// No description provided for @voiceRecordingDiscarded.
  ///
  /// In en, this message translates to:
  /// **'Voice recording discarded.'**
  String get voiceRecordingDiscarded;

  /// No description provided for @noVoiceFileWasCreated.
  ///
  /// In en, this message translates to:
  /// **'No voice file was created.'**
  String get noVoiceFileWasCreated;

  /// No description provided for @theVoiceRecordingIsEmptyIf.
  ///
  /// In en, this message translates to:
  /// **'The voice recording is empty. Check that your microphone works and try again.'**
  String get theVoiceRecordingIsEmptyIf;

  /// No description provided for @voiceMessageIsStillPreparing.
  ///
  /// In en, this message translates to:
  /// **'Voice message is still preparing.'**
  String get voiceMessageIsStillPreparing;

  /// No description provided for @couldNotPlayVoiceMessageIf.
  ///
  /// In en, this message translates to:
  /// **'Couldn’t play the voice message. Check your volume and try again.'**
  String get couldNotPlayVoiceMessageIf;

  /// No description provided for @localFileNoLongerExistsCannot.
  ///
  /// In en, this message translates to:
  /// **'The file is no longer on this device, so it can’t be sent again.'**
  String get localFileNoLongerExistsCannot;

  /// No description provided for @conversationInformation.
  ///
  /// In en, this message translates to:
  /// **'Conversation information'**
  String get conversationInformation;

  /// No description provided for @dangerZone.
  ///
  /// In en, this message translates to:
  /// **'Danger zone'**
  String get dangerZone;

  /// No description provided for @sticker.
  ///
  /// In en, this message translates to:
  /// **'Sticker'**
  String get sticker;

  /// No description provided for @removeMember.
  ///
  /// In en, this message translates to:
  /// **'Remove member?'**
  String get removeMember;

  /// No description provided for @remove.
  ///
  /// In en, this message translates to:
  /// **'Remove'**
  String get remove;

  /// No description provided for @deleteConversation.
  ///
  /// In en, this message translates to:
  /// **'Delete conversation?'**
  String get deleteConversation;

  /// No description provided for @thisWillPermanentlyDeleteThisConversation.
  ///
  /// In en, this message translates to:
  /// **'This will permanently delete this conversation for all members. This action cannot be undone.'**
  String get thisWillPermanentlyDeleteThisConversation;

  /// No description provided for @conversationInfo.
  ///
  /// In en, this message translates to:
  /// **'Conversation info'**
  String get conversationInfo;

  /// No description provided for @email.
  ///
  /// In en, this message translates to:
  /// **'Email'**
  String get email;

  /// No description provided for @phone.
  ///
  /// In en, this message translates to:
  /// **'Phone'**
  String get phone;

  /// No description provided for @title.
  ///
  /// In en, this message translates to:
  /// **'Title'**
  String get title;

  /// No description provided for @update.
  ///
  /// In en, this message translates to:
  /// **'Update'**
  String get update;

  /// No description provided for @addMember.
  ///
  /// In en, this message translates to:
  /// **'Add member'**
  String get addMember;

  /// No description provided for @makeAdmin.
  ///
  /// In en, this message translates to:
  /// **'Make admin'**
  String get makeAdmin;

  /// No description provided for @makeMember.
  ///
  /// In en, this message translates to:
  /// **'Make member'**
  String get makeMember;

  /// No description provided for @you.
  ///
  /// In en, this message translates to:
  /// **'You'**
  String get you;

  /// No description provided for @changeRoleOrRemove.
  ///
  /// In en, this message translates to:
  /// **'Change role or remove'**
  String get changeRoleOrRemove;

  /// No description provided for @titleCannotBeEmpty.
  ///
  /// In en, this message translates to:
  /// **'Title cannot be empty.'**
  String get titleCannotBeEmpty;

  /// No description provided for @conversationInformationUpdated.
  ///
  /// In en, this message translates to:
  /// **'Conversation information updated.'**
  String get conversationInformationUpdated;

  /// No description provided for @couldNotRenderImage.
  ///
  /// In en, this message translates to:
  /// **'Could not render image'**
  String get couldNotRenderImage;

  /// No description provided for @imagePreviewNotAvailable.
  ///
  /// In en, this message translates to:
  /// **'Image preview not available'**
  String get imagePreviewNotAvailable;

  /// No description provided for @searchSharedContent.
  ///
  /// In en, this message translates to:
  /// **'Search shared content…'**
  String get searchSharedContent;

  /// No description provided for @open.
  ///
  /// In en, this message translates to:
  /// **'Open'**
  String get open;

  /// No description provided for @copyLink.
  ///
  /// In en, this message translates to:
  /// **'Copy link'**
  String get copyLink;

  /// No description provided for @openInExternalViewer.
  ///
  /// In en, this message translates to:
  /// **'Open in external viewer'**
  String get openInExternalViewer;

  /// No description provided for @couldNotOpenLink.
  ///
  /// In en, this message translates to:
  /// **'Could not open link.'**
  String get couldNotOpenLink;

  /// No description provided for @yourAccountHasBeenDeleted.
  ///
  /// In en, this message translates to:
  /// **'Your account has been deleted.'**
  String get yourAccountHasBeenDeleted;

  /// No description provided for @confirmDeletion.
  ///
  /// In en, this message translates to:
  /// **'Confirm deletion'**
  String get confirmDeletion;

  /// No description provided for @nexus.
  ///
  /// In en, this message translates to:
  /// **'Nexus'**
  String get nexus;

  /// No description provided for @academicSystem.
  ///
  /// In en, this message translates to:
  /// **'Team workspace'**
  String get academicSystem;

  /// No description provided for @signInWithYourUniversityCredentials.
  ///
  /// In en, this message translates to:
  /// **'Sign in with your work email'**
  String get signInWithYourUniversityCredentials;

  /// No description provided for @restoreMyAccount.
  ///
  /// In en, this message translates to:
  /// **'Restore my account'**
  String get restoreMyAccount;

  /// No description provided for @studentUniversityEdu.
  ///
  /// In en, this message translates to:
  /// **'name@company.com'**
  String get studentUniversityEdu;

  /// No description provided for @continueAction.
  ///
  /// In en, this message translates to:
  /// **'Continue'**
  String get continueAction;

  /// No description provided for @universityEmail.
  ///
  /// In en, this message translates to:
  /// **'Work email'**
  String get universityEmail;

  /// No description provided for @editSubmission.
  ///
  /// In en, this message translates to:
  /// **'Edit submission'**
  String get editSubmission;

  /// No description provided for @myWork.
  ///
  /// In en, this message translates to:
  /// **'My work'**
  String get myWork;

  /// No description provided for @saveChanges.
  ///
  /// In en, this message translates to:
  /// **'Save changes'**
  String get saveChanges;

  /// No description provided for @couldNotLoadYourSubmission.
  ///
  /// In en, this message translates to:
  /// **'Could not load your submission'**
  String get couldNotLoadYourSubmission;

  /// No description provided for @addAtLeastOneFile.
  ///
  /// In en, this message translates to:
  /// **'Add at least one file'**
  String get addAtLeastOneFile;

  /// No description provided for @youNeedAtLeastOneAttachment.
  ///
  /// In en, this message translates to:
  /// **'You need at least one attachment before you can save.'**
  String get youNeedAtLeastOneAttachment;

  /// No description provided for @addAttachment.
  ///
  /// In en, this message translates to:
  /// **'Add attachment'**
  String get addAttachment;

  /// No description provided for @tapToAddAnotherFileTo.
  ///
  /// In en, this message translates to:
  /// **'Tap to add another file to your submission.'**
  String get tapToAddAnotherFileTo;

  /// No description provided for @download.
  ///
  /// In en, this message translates to:
  /// **'Download'**
  String get download;

  /// No description provided for @replace.
  ///
  /// In en, this message translates to:
  /// **'Replace'**
  String get replace;

  /// No description provided for @thisSubmissionHasBeenGradedAnd.
  ///
  /// In en, this message translates to:
  /// **'This submission has been reviewed and is now read-only.'**
  String get thisSubmissionHasBeenGradedAnd;

  /// No description provided for @lockedDeadlinePassed.
  ///
  /// In en, this message translates to:
  /// **'Locked — Deadline passed'**
  String get lockedDeadlinePassed;

  /// No description provided for @theDeadlineHasPassedThisSubmission.
  ///
  /// In en, this message translates to:
  /// **'The deadline has passed. This submission is now read-only.'**
  String get theDeadlineHasPassedThisSubmission;

  /// No description provided for @loading.
  ///
  /// In en, this message translates to:
  /// **'Loading…'**
  String get loading;

  /// No description provided for @pleaseWaitWhileYourSubmissionLoads.
  ///
  /// In en, this message translates to:
  /// **'Please wait while your submission loads.'**
  String get pleaseWaitWhileYourSubmissionLoads;

  /// No description provided for @couldNotUploadTheFile.
  ///
  /// In en, this message translates to:
  /// **'Could not upload the file.'**
  String get couldNotUploadTheFile;

  /// No description provided for @thisFileHasNoAssetId.
  ///
  /// In en, this message translates to:
  /// **'This file hasn’t finished uploading yet.'**
  String get thisFileHasNoAssetId;

  /// No description provided for @couldNotResolveTheDownloadLink.
  ///
  /// In en, this message translates to:
  /// **'Could not resolve the download link.'**
  String get couldNotResolveTheDownloadLink;

  /// No description provided for @couldNotDownloadTheFile.
  ///
  /// In en, this message translates to:
  /// **'Could not download the file.'**
  String get couldNotDownloadTheFile;

  /// No description provided for @couldNotUpdateTheSubmission.
  ///
  /// In en, this message translates to:
  /// **'Could not update the submission.'**
  String get couldNotUpdateTheSubmission;

  /// No description provided for @existingSubmission.
  ///
  /// In en, this message translates to:
  /// **'Existing submission'**
  String get existingSubmission;

  /// No description provided for @saveGrade.
  ///
  /// In en, this message translates to:
  /// **'Save score'**
  String get saveGrade;

  /// No description provided for @attachments.
  ///
  /// In en, this message translates to:
  /// **'Attachments'**
  String get attachments;

  /// No description provided for @noAttachments.
  ///
  /// In en, this message translates to:
  /// **'No attachments'**
  String get noAttachments;

  /// No description provided for @noSubmissionsYet.
  ///
  /// In en, this message translates to:
  /// **'No submissions yet.'**
  String get noSubmissionsYet;

  /// No description provided for @myWork2.
  ///
  /// In en, this message translates to:
  /// **'My Work'**
  String get myWork2;

  /// No description provided for @uploadSubmission.
  ///
  /// In en, this message translates to:
  /// **'Upload Submission'**
  String get uploadSubmission;

  /// No description provided for @addAtLeastOneFileTo.
  ///
  /// In en, this message translates to:
  /// **'Add at least one file to submit.'**
  String get addAtLeastOneFileTo;

  /// No description provided for @note.
  ///
  /// In en, this message translates to:
  /// **'Note'**
  String get note;

  /// No description provided for @noteIsKeptOnThisScreen.
  ///
  /// In en, this message translates to:
  /// **'The note stays on this screen and isn’t sent with your submission.'**
  String get noteIsKeptOnThisScreen;

  /// No description provided for @mySubmission.
  ///
  /// In en, this message translates to:
  /// **'My Submission'**
  String get mySubmission;

  /// No description provided for @gradeFeedback.
  ///
  /// In en, this message translates to:
  /// **'Score & feedback'**
  String get gradeFeedback;

  /// No description provided for @theDeadlineHasPassedYouCan.
  ///
  /// In en, this message translates to:
  /// **'The deadline has passed. You can no longer submit or edit your work.'**
  String get theDeadlineHasPassedYouCan;

  /// No description provided for @noFilesAttachedYetAddAt.
  ///
  /// In en, this message translates to:
  /// **'No files attached yet. Add at least one to continue.'**
  String get noFilesAttachedYetAddAt;

  /// No description provided for @grade.
  ///
  /// In en, this message translates to:
  /// **'Score'**
  String get grade;

  /// No description provided for @feedbackOptional.
  ///
  /// In en, this message translates to:
  /// **'Feedback (optional)'**
  String get feedbackOptional;

  /// No description provided for @addANoteForYourInstructor.
  ///
  /// In en, this message translates to:
  /// **'Add a note for the reviewer...'**
  String get addANoteForYourInstructor;

  /// No description provided for @addAtLeastOneAttachment.
  ///
  /// In en, this message translates to:
  /// **'Add at least one attachment.'**
  String get addAtLeastOneAttachment;

  /// No description provided for @submissionReturnedByYourInstructorUpdate.
  ///
  /// In en, this message translates to:
  /// **'Your submission was sent back for changes. Update it.'**
  String get submissionReturnedByYourInstructorUpdate;

  /// No description provided for @draftSaved.
  ///
  /// In en, this message translates to:
  /// **'Draft saved.'**
  String get draftSaved;

  /// No description provided for @couldNotSubmitTheTask.
  ///
  /// In en, this message translates to:
  /// **'Could not submit the task.'**
  String get couldNotSubmitTheTask;

  /// No description provided for @couldNotLoadTheSubmissions.
  ///
  /// In en, this message translates to:
  /// **'Could not load the submissions.'**
  String get couldNotLoadTheSubmissions;

  /// No description provided for @enterAValidGrade.
  ///
  /// In en, this message translates to:
  /// **'Enter a valid score.'**
  String get enterAValidGrade;

  /// No description provided for @gradeSaved.
  ///
  /// In en, this message translates to:
  /// **'Score saved.'**
  String get gradeSaved;

  /// No description provided for @couldNotGradeTheSubmission.
  ///
  /// In en, this message translates to:
  /// **'Could not review the submission.'**
  String get couldNotGradeTheSubmission;

  /// No description provided for @invalidDownloadLink.
  ///
  /// In en, this message translates to:
  /// **'Invalid download link.'**
  String get invalidDownloadLink;

  /// No description provided for @shareThisCodeSoClassmatesCan.
  ///
  /// In en, this message translates to:
  /// **'Share this code so teammates can join this workspace.'**
  String get shareThisCodeSoClassmatesCan;

  /// No description provided for @codeCopied.
  ///
  /// In en, this message translates to:
  /// **'Code copied'**
  String get codeCopied;

  /// No description provided for @removeMember2.
  ///
  /// In en, this message translates to:
  /// **'Remove member'**
  String get removeMember2;

  /// No description provided for @workspaceMembers.
  ///
  /// In en, this message translates to:
  /// **'Workspace members'**
  String get workspaceMembers;

  /// No description provided for @invite.
  ///
  /// In en, this message translates to:
  /// **'Invite'**
  String get invite;

  /// No description provided for @code.
  ///
  /// In en, this message translates to:
  /// **'Code'**
  String get code;

  /// No description provided for @couldNotLoadMembers.
  ///
  /// In en, this message translates to:
  /// **'Could not load members'**
  String get couldNotLoadMembers;

  /// No description provided for @noMembersYet.
  ///
  /// In en, this message translates to:
  /// **'No members yet'**
  String get noMembersYet;

  /// No description provided for @shareTheWorkspaceCodeSoClassmates.
  ///
  /// In en, this message translates to:
  /// **'Share the workspace code so teammates can join.'**
  String get shareTheWorkspaceCodeSoClassmates;

  /// No description provided for @memberActions.
  ///
  /// In en, this message translates to:
  /// **'Member actions'**
  String get memberActions;

  /// No description provided for @makeModerator.
  ///
  /// In en, this message translates to:
  /// **'Make moderator'**
  String get makeModerator;

  /// No description provided for @nameUniversityEdu.
  ///
  /// In en, this message translates to:
  /// **'name@company.com'**
  String get nameUniversityEdu;

  /// No description provided for @role.
  ///
  /// In en, this message translates to:
  /// **'Role'**
  String get role;

  /// No description provided for @add.
  ///
  /// In en, this message translates to:
  /// **'Add'**
  String get add;

  /// No description provided for @workspaceCode.
  ///
  /// In en, this message translates to:
  /// **'Workspace code'**
  String get workspaceCode;

  /// No description provided for @copyCode.
  ///
  /// In en, this message translates to:
  /// **'Copy code'**
  String get copyCode;

  /// No description provided for @confirmMember.
  ///
  /// In en, this message translates to:
  /// **'Confirm member'**
  String get confirmMember;

  /// No description provided for @newConversation2.
  ///
  /// In en, this message translates to:
  /// **'New conversation'**
  String get newConversation2;

  /// No description provided for @direct.
  ///
  /// In en, this message translates to:
  /// **'Direct'**
  String get direct;

  /// No description provided for @group.
  ///
  /// In en, this message translates to:
  /// **'Group'**
  String get group;

  /// No description provided for @eGSeniorSeminarCohortB.
  ///
  /// In en, this message translates to:
  /// **'e.g., Senior Seminar Cohort B'**
  String get eGSeniorSeminarCohortB;

  /// No description provided for @summaryOfObjectivesTopicFocusOr.
  ///
  /// In en, this message translates to:
  /// **'Summary of objectives, topic focus, or collaboration scope...'**
  String get summaryOfObjectivesTopicFocusOr;

  /// No description provided for @searchUsersByNameOrUsername.
  ///
  /// In en, this message translates to:
  /// **'Search users by name or username...'**
  String get searchUsersByNameOrUsername;

  /// No description provided for @conversationType.
  ///
  /// In en, this message translates to:
  /// **'Conversation type'**
  String get conversationType;

  /// No description provided for @suggestedUsers.
  ///
  /// In en, this message translates to:
  /// **'Suggested users'**
  String get suggestedUsers;

  /// No description provided for @verifyCode.
  ///
  /// In en, this message translates to:
  /// **'Verify code'**
  String get verifyCode;

  /// No description provided for @accountRestoredSuccessfully.
  ///
  /// In en, this message translates to:
  /// **'Account restored successfully.'**
  String get accountRestoredSuccessfully;

  /// No description provided for @confirmRestore.
  ///
  /// In en, this message translates to:
  /// **'Confirm restore'**
  String get confirmRestore;

  /// No description provided for @enterYourUniversityEmailToReactivate.
  ///
  /// In en, this message translates to:
  /// **'Enter your work email to reactivate your account'**
  String get enterYourUniversityEmailToReactivate;

  /// No description provided for @sendRestoreCode.
  ///
  /// In en, this message translates to:
  /// **'Send restore code'**
  String get sendRestoreCode;

  /// No description provided for @couldNotOpenThePhoto.
  ///
  /// In en, this message translates to:
  /// **'Could not open the photo.'**
  String get couldNotOpenThePhoto;

  /// No description provided for @couldNotCreateTheSticker.
  ///
  /// In en, this message translates to:
  /// **'Could not create the sticker.'**
  String get couldNotCreateTheSticker;

  /// No description provided for @pinchToZoomAndDragTo.
  ///
  /// In en, this message translates to:
  /// **'Pinch to zoom and drag to move the photo.'**
  String get pinchToZoomAndDragTo;

  /// No description provided for @shape.
  ///
  /// In en, this message translates to:
  /// **'Shape'**
  String get shape;

  /// No description provided for @stickerShapeRounded.
  ///
  /// In en, this message translates to:
  /// **'Rounded'**
  String get stickerShapeRounded;

  /// No description provided for @stickerShapeCircle.
  ///
  /// In en, this message translates to:
  /// **'Circle'**
  String get stickerShapeCircle;

  /// No description provided for @stickerShapeFull.
  ///
  /// In en, this message translates to:
  /// **'Full'**
  String get stickerShapeFull;

  /// No description provided for @whiteOutline.
  ///
  /// In en, this message translates to:
  /// **'White outline'**
  String get whiteOutline;

  /// No description provided for @caption.
  ///
  /// In en, this message translates to:
  /// **'Caption'**
  String get caption;

  /// No description provided for @createSticker.
  ///
  /// In en, this message translates to:
  /// **'Create sticker'**
  String get createSticker;

  /// No description provided for @addTextOptional.
  ///
  /// In en, this message translates to:
  /// **'Add text (optional)'**
  String get addTextOptional;

  /// No description provided for @saveSend.
  ///
  /// In en, this message translates to:
  /// **'Save & send'**
  String get saveSend;

  /// No description provided for @preparingPreviews.
  ///
  /// In en, this message translates to:
  /// **'Preparing previews…'**
  String get preparingPreviews;

  /// No description provided for @noImagesToImport.
  ///
  /// In en, this message translates to:
  /// **'No images to import.'**
  String get noImagesToImport;

  /// No description provided for @savePack.
  ///
  /// In en, this message translates to:
  /// **'Save Pack'**
  String get savePack;

  /// No description provided for @myPack.
  ///
  /// In en, this message translates to:
  /// **'My pack'**
  String get myPack;

  /// No description provided for @frameSticker.
  ///
  /// In en, this message translates to:
  /// **'Frame sticker'**
  String get frameSticker;

  /// No description provided for @reviewStickerPack.
  ///
  /// In en, this message translates to:
  /// **'Review sticker pack'**
  String get reviewStickerPack;

  /// No description provided for @packName.
  ///
  /// In en, this message translates to:
  /// **'Pack name'**
  String get packName;

  /// No description provided for @unreadableImage.
  ///
  /// In en, this message translates to:
  /// **'Unreadable image'**
  String get unreadableImage;

  /// No description provided for @noAttachments2.
  ///
  /// In en, this message translates to:
  /// **'No attachments.'**
  String get noAttachments2;

  /// No description provided for @gradeSubmission.
  ///
  /// In en, this message translates to:
  /// **'Review submission'**
  String get gradeSubmission;

  /// No description provided for @score.
  ///
  /// In en, this message translates to:
  /// **'Score'**
  String get score;

  /// No description provided for @enterScore.
  ///
  /// In en, this message translates to:
  /// **'Enter score'**
  String get enterScore;

  /// No description provided for @feedbackComments.
  ///
  /// In en, this message translates to:
  /// **'Feedback comments'**
  String get feedbackComments;

  /// No description provided for @addConstructiveFeedback.
  ///
  /// In en, this message translates to:
  /// **'Add constructive feedback...'**
  String get addConstructiveFeedback;

  /// No description provided for @submitGrade.
  ///
  /// In en, this message translates to:
  /// **'Submit review'**
  String get submitGrade;

  /// No description provided for @couldNotLoadMoreSubmissions.
  ///
  /// In en, this message translates to:
  /// **'Could not load more submissions.'**
  String get couldNotLoadMoreSubmissions;

  /// No description provided for @submissionGraded.
  ///
  /// In en, this message translates to:
  /// **'Submission reviewed.'**
  String get submissionGraded;

  /// No description provided for @toUpdateYourFilesUseEdit.
  ///
  /// In en, this message translates to:
  /// **'To update your files, use “Edit submission” from the task menu (⋮).'**
  String get toUpdateYourFilesUseEdit;

  /// No description provided for @deliverTask.
  ///
  /// In en, this message translates to:
  /// **'Publish task'**
  String get deliverTask;

  /// No description provided for @deliverThisTaskToAllMembers.
  ///
  /// In en, this message translates to:
  /// **'Publish this task to all members? They will be able to submit their work.'**
  String get deliverThisTaskToAllMembers;

  /// No description provided for @deliver.
  ///
  /// In en, this message translates to:
  /// **'Publish'**
  String get deliver;

  /// No description provided for @taskDetails.
  ///
  /// In en, this message translates to:
  /// **'Task details'**
  String get taskDetails;

  /// No description provided for @uploadFiles.
  ///
  /// In en, this message translates to:
  /// **'Upload files'**
  String get uploadFiles;

  /// No description provided for @upTo50mbEach.
  ///
  /// In en, this message translates to:
  /// **'Up to 50MB each'**
  String get upTo50mbEach;

  /// No description provided for @removeFile.
  ///
  /// In en, this message translates to:
  /// **'Remove file'**
  String get removeFile;

  /// No description provided for @deadlinePassed.
  ///
  /// In en, this message translates to:
  /// **'Deadline passed'**
  String get deadlinePassed;

  /// No description provided for @theDeadlineHasPassedYouCan2.
  ///
  /// In en, this message translates to:
  /// **'The deadline has passed. You can no longer submit.'**
  String get theDeadlineHasPassedYouCan2;

  /// No description provided for @returnedByYourInstructor.
  ///
  /// In en, this message translates to:
  /// **'Sent back for changes.'**
  String get returnedByYourInstructor;

  /// No description provided for @submissionSent.
  ///
  /// In en, this message translates to:
  /// **'Submission sent.'**
  String get submissionSent;

  /// No description provided for @theDeadlineHasPassedThisSubmission2.
  ///
  /// In en, this message translates to:
  /// **'The deadline has passed — this submission can no longer be updated.'**
  String get theDeadlineHasPassedThisSubmission2;

  /// No description provided for @addAtLeastOneFileBefore.
  ///
  /// In en, this message translates to:
  /// **'Add at least one file before submitting.'**
  String get addAtLeastOneFileBefore;

  /// No description provided for @thisTaskIsAlreadyDelivered.
  ///
  /// In en, this message translates to:
  /// **'This task is already published.'**
  String get thisTaskIsAlreadyDelivered;

  /// No description provided for @couldNotDeliverTheTask.
  ///
  /// In en, this message translates to:
  /// **'Couldn’t publish the task.'**
  String get couldNotDeliverTheTask;

  /// No description provided for @deleteTask2.
  ///
  /// In en, this message translates to:
  /// **'Delete Task?'**
  String get deleteTask2;

  /// No description provided for @workspaceTasks.
  ///
  /// In en, this message translates to:
  /// **'Workspace tasks'**
  String get workspaceTasks;

  /// No description provided for @tasks.
  ///
  /// In en, this message translates to:
  /// **'Tasks'**
  String get tasks;

  /// No description provided for @newTask.
  ///
  /// In en, this message translates to:
  /// **'New task'**
  String get newTask;

  /// No description provided for @couldNotLoadTasks.
  ///
  /// In en, this message translates to:
  /// **'Could not load tasks'**
  String get couldNotLoadTasks;

  /// No description provided for @loadMoreTasks.
  ///
  /// In en, this message translates to:
  /// **'Load more tasks'**
  String get loadMoreTasks;

  /// No description provided for @createFirstTask.
  ///
  /// In en, this message translates to:
  /// **'Create first task'**
  String get createFirstTask;

  /// No description provided for @updateYourFilesBeforeTheDeadline.
  ///
  /// In en, this message translates to:
  /// **'Update your files before the deadline'**
  String get updateYourFilesBeforeTheDeadline;

  /// No description provided for @taskActions.
  ///
  /// In en, this message translates to:
  /// **'Task actions'**
  String get taskActions;

  /// No description provided for @taskDeliveredToMembers.
  ///
  /// In en, this message translates to:
  /// **'Task published to members.'**
  String get taskDeliveredToMembers;

  /// No description provided for @comments.
  ///
  /// In en, this message translates to:
  /// **'Comments'**
  String get comments;

  /// No description provided for @saveAsDraft.
  ///
  /// In en, this message translates to:
  /// **'Save as draft'**
  String get saveAsDraft;

  /// No description provided for @newTaskPublishHint.
  ///
  /// In en, this message translates to:
  /// **'Members can see this task only after you publish it.'**
  String get newTaskPublishHint;

  /// No description provided for @taskSavedAsDraft.
  ///
  /// In en, this message translates to:
  /// **'Saved as a draft. Publish it when you’re ready for members to see it.'**
  String get taskSavedAsDraft;

  /// No description provided for @taskSavedButNotPublished.
  ///
  /// In en, this message translates to:
  /// **'Saved as a draft, but it couldn’t be published. Try again from the task’s menu (⋮).'**
  String get taskSavedButNotPublished;

  /// No description provided for @couldNotCreateTheTask.
  ///
  /// In en, this message translates to:
  /// **'Could not create the task.'**
  String get couldNotCreateTheTask;

  /// No description provided for @taskDeleted.
  ///
  /// In en, this message translates to:
  /// **'Task deleted.'**
  String get taskDeleted;

  /// No description provided for @couldNotDeleteTheTask.
  ///
  /// In en, this message translates to:
  /// **'Could not delete the task.'**
  String get couldNotDeleteTheTask;

  /// No description provided for @taskUpdated.
  ///
  /// In en, this message translates to:
  /// **'Task updated.'**
  String get taskUpdated;

  /// No description provided for @couldNotUpdateTheTask.
  ///
  /// In en, this message translates to:
  /// **'Could not update the task.'**
  String get couldNotUpdateTheTask;

  /// No description provided for @workspaceActions.
  ///
  /// In en, this message translates to:
  /// **'Workspace actions'**
  String get workspaceActions;

  /// No description provided for @retrySavingWorkspaceChanges.
  ///
  /// In en, this message translates to:
  /// **'Retry saving workspace changes'**
  String get retrySavingWorkspaceChanges;

  /// No description provided for @deleteWorkspace.
  ///
  /// In en, this message translates to:
  /// **'Delete Workspace'**
  String get deleteWorkspace;

  /// No description provided for @thisPermanentlyDeletesTheWorkspaceMembers.
  ///
  /// In en, this message translates to:
  /// **'This permanently deletes the workspace, members, tasks, and announcements. This cannot be undone.'**
  String get thisPermanentlyDeletesTheWorkspaceMembers;

  /// No description provided for @leaveWorkspace2.
  ///
  /// In en, this message translates to:
  /// **'Leave Workspace'**
  String get leaveWorkspace2;

  /// No description provided for @editWorkspace.
  ///
  /// In en, this message translates to:
  /// **'Edit workspace'**
  String get editWorkspace;

  /// No description provided for @nameDescriptionAndCover.
  ///
  /// In en, this message translates to:
  /// **'Name, description and cover'**
  String get nameDescriptionAndCover;

  /// No description provided for @rejoinLaterWithTheInviteCode.
  ///
  /// In en, this message translates to:
  /// **'Rejoin later with the invite code.'**
  String get rejoinLaterWithTheInviteCode;

  /// No description provided for @deleteWorkspace2.
  ///
  /// In en, this message translates to:
  /// **'Delete workspace'**
  String get deleteWorkspace2;

  /// No description provided for @removesMembersTasksAndAnnouncements.
  ///
  /// In en, this message translates to:
  /// **'Removes members, tasks and announcements.'**
  String get removesMembersTasksAndAnnouncements;

  /// No description provided for @archived.
  ///
  /// In en, this message translates to:
  /// **'Archived'**
  String get archived;

  /// No description provided for @joinCodeCopied.
  ///
  /// In en, this message translates to:
  /// **'Join code copied.'**
  String get joinCodeCopied;

  /// No description provided for @addMember2.
  ///
  /// In en, this message translates to:
  /// **'Add member?'**
  String get addMember2;

  /// No description provided for @searchByUsernameOrEmail.
  ///
  /// In en, this message translates to:
  /// **'Search by username or email'**
  String get searchByUsernameOrEmail;

  /// No description provided for @chatBubbleColor.
  ///
  /// In en, this message translates to:
  /// **'Chat bubble color'**
  String get chatBubbleColor;

  /// No description provided for @yourMessageBubblesInAllChats.
  ///
  /// In en, this message translates to:
  /// **'Your message bubbles in all chats on this device.'**
  String get yourMessageBubblesInAllChats;

  /// No description provided for @sendAttachment.
  ///
  /// In en, this message translates to:
  /// **'Send attachment?'**
  String get sendAttachment;

  /// No description provided for @send.
  ///
  /// In en, this message translates to:
  /// **'Send'**
  String get send;

  /// No description provided for @retrySend2.
  ///
  /// In en, this message translates to:
  /// **'Retry Send'**
  String get retrySend2;

  /// No description provided for @deleteMessage2.
  ///
  /// In en, this message translates to:
  /// **'Delete Message'**
  String get deleteMessage2;

  /// No description provided for @deleteMessage3.
  ///
  /// In en, this message translates to:
  /// **'Delete message?'**
  String get deleteMessage3;

  /// No description provided for @deleteForEveryone.
  ///
  /// In en, this message translates to:
  /// **'Delete for everyone'**
  String get deleteForEveryone;

  /// No description provided for @removesThisMessageForAllParticipants.
  ///
  /// In en, this message translates to:
  /// **'Removes this message for all participants.'**
  String get removesThisMessageForAllParticipants;

  /// No description provided for @deleteForMe.
  ///
  /// In en, this message translates to:
  /// **'Delete for me'**
  String get deleteForMe;

  /// No description provided for @thisMessageWasDeleted.
  ///
  /// In en, this message translates to:
  /// **'This message was deleted'**
  String get thisMessageWasDeleted;

  /// No description provided for @couldNotOpenTheLink.
  ///
  /// In en, this message translates to:
  /// **'Could not open the link.'**
  String get couldNotOpenTheLink;

  /// No description provided for @jumpToRepliedMessage.
  ///
  /// In en, this message translates to:
  /// **'Jump to replied message'**
  String get jumpToRepliedMessage;

  /// No description provided for @closeSearch.
  ///
  /// In en, this message translates to:
  /// **'Close search'**
  String get closeSearch;

  /// No description provided for @searchInThisConversation.
  ///
  /// In en, this message translates to:
  /// **'Search in this conversation'**
  String get searchInThisConversation;

  /// No description provided for @adminModeratorAccessOnly.
  ///
  /// In en, this message translates to:
  /// **'Admin/Moderator access only'**
  String get adminModeratorAccessOnly;

  /// No description provided for @enterTitle.
  ///
  /// In en, this message translates to:
  /// **'Enter title...'**
  String get enterTitle;

  /// No description provided for @content.
  ///
  /// In en, this message translates to:
  /// **'Content'**
  String get content;

  /// No description provided for @writeYourAnnouncement.
  ///
  /// In en, this message translates to:
  /// **'Write your announcement...'**
  String get writeYourAnnouncement;

  /// No description provided for @pdfImagesAndDocumentsUpTo.
  ///
  /// In en, this message translates to:
  /// **'PDF, images, and documents up to 50MB.'**
  String get pdfImagesAndDocumentsUpTo;

  /// No description provided for @couldNotUploadTheFiles.
  ///
  /// In en, this message translates to:
  /// **'Could not upload the files.'**
  String get couldNotUploadTheFiles;

  /// No description provided for @pickADeadlineInTheFuture.
  ///
  /// In en, this message translates to:
  /// **'Pick a deadline in the future.'**
  String get pickADeadlineInTheFuture;

  /// No description provided for @taskTitle.
  ///
  /// In en, this message translates to:
  /// **'Task title'**
  String get taskTitle;

  /// No description provided for @taskDescription.
  ///
  /// In en, this message translates to:
  /// **'Task description'**
  String get taskDescription;

  /// No description provided for @deadline.
  ///
  /// In en, this message translates to:
  /// **'Deadline'**
  String get deadline;

  /// No description provided for @deadlineMustBeInTheFuture.
  ///
  /// In en, this message translates to:
  /// **'Deadline must be in the future.'**
  String get deadlineMustBeInTheFuture;

  /// No description provided for @points.
  ///
  /// In en, this message translates to:
  /// **'Points'**
  String get points;

  /// No description provided for @visibility.
  ///
  /// In en, this message translates to:
  /// **'Visibility'**
  String get visibility;

  /// No description provided for @downloadFile.
  ///
  /// In en, this message translates to:
  /// **'Download file'**
  String get downloadFile;

  /// No description provided for @pdfImagesAndDocumentsUpTo2.
  ///
  /// In en, this message translates to:
  /// **'PDF, images and documents up to 50MB'**
  String get pdfImagesAndDocumentsUpTo2;

  /// No description provided for @tapToChangeTheCover.
  ///
  /// In en, this message translates to:
  /// **'Tap to change the cover'**
  String get tapToChangeTheCover;

  /// No description provided for @zoomOut.
  ///
  /// In en, this message translates to:
  /// **'Zoom out'**
  String get zoomOut;

  /// No description provided for @zoomIn.
  ///
  /// In en, this message translates to:
  /// **'Zoom in'**
  String get zoomIn;

  /// No description provided for @createTask.
  ///
  /// In en, this message translates to:
  /// **'Create task'**
  String get createTask;

  /// No description provided for @loading2.
  ///
  /// In en, this message translates to:
  /// **'Loading'**
  String get loading2;

  /// No description provided for @fewerPoints.
  ///
  /// In en, this message translates to:
  /// **'Fewer points'**
  String get fewerPoints;

  /// No description provided for @morePoints.
  ///
  /// In en, this message translates to:
  /// **'More points'**
  String get morePoints;

  /// No description provided for @sendComment.
  ///
  /// In en, this message translates to:
  /// **'Send comment'**
  String get sendComment;

  /// No description provided for @enterThe6DigitVerificationCode.
  ///
  /// In en, this message translates to:
  /// **'Enter the 6-digit verification code we sent to'**
  String get enterThe6DigitVerificationCode;

  /// No description provided for @pasteCode.
  ///
  /// In en, this message translates to:
  /// **'Paste code'**
  String get pasteCode;

  /// No description provided for @resendCode.
  ///
  /// In en, this message translates to:
  /// **'Resend code'**
  String get resendCode;

  /// No description provided for @verificationCode.
  ///
  /// In en, this message translates to:
  /// **'Verification code'**
  String get verificationCode;

  /// No description provided for @darkMode.
  ///
  /// In en, this message translates to:
  /// **'Dark mode'**
  String get darkMode;

  /// No description provided for @appliesToEveryRedesignedScreen.
  ///
  /// In en, this message translates to:
  /// **'Applies to the whole app'**
  String get appliesToEveryRedesignedScreen;

  /// No description provided for @clearSearch.
  ///
  /// In en, this message translates to:
  /// **'Clear search'**
  String get clearSearch;

  /// No description provided for @couldNotOpenThoseFiles.
  ///
  /// In en, this message translates to:
  /// **'Could not open those files.'**
  String get couldNotOpenThoseFiles;

  /// No description provided for @deleteSticker.
  ///
  /// In en, this message translates to:
  /// **'Delete sticker'**
  String get deleteSticker;

  /// No description provided for @deleteSticker2.
  ///
  /// In en, this message translates to:
  /// **'Delete sticker?'**
  String get deleteSticker2;

  /// No description provided for @itWillBeRemovedFromThis.
  ///
  /// In en, this message translates to:
  /// **'It will be removed from this device.'**
  String get itWillBeRemovedFromThis;

  /// No description provided for @favourites.
  ///
  /// In en, this message translates to:
  /// **'Favourites'**
  String get favourites;

  /// No description provided for @recent.
  ///
  /// In en, this message translates to:
  /// **'Recent'**
  String get recent;

  /// No description provided for @importPack.
  ///
  /// In en, this message translates to:
  /// **'Import pack'**
  String get importPack;

  /// No description provided for @deletePack.
  ///
  /// In en, this message translates to:
  /// **'Delete pack'**
  String get deletePack;

  /// No description provided for @deleteAnnouncementBody.
  ///
  /// In en, this message translates to:
  /// **'This action cannot be undone. All comments and attachments will also be removed.'**
  String get deleteAnnouncementBody;

  /// No description provided for @deactivateConfirmBody.
  ///
  /// In en, this message translates to:
  /// **'Are you sure you want to deactivate your account? You can restore it later by logging in again.'**
  String get deactivateConfirmBody;

  /// No description provided for @deactivateSubtitle.
  ///
  /// In en, this message translates to:
  /// **'This will deactivate your account. You can restore it by logging in again.'**
  String get deactivateSubtitle;

  /// No description provided for @confirmAddMemberBody.
  ///
  /// In en, this message translates to:
  /// **'Is this the person you want to add for “{email}”?'**
  String confirmAddMemberBody(String email);

  /// No description provided for @couldNotOpenAutomatically.
  ///
  /// In en, this message translates to:
  /// **'Could not open it automatically.'**
  String get couldNotOpenAutomatically;

  /// No description provided for @typeAtLeastChars.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{Type at least 1 character to search.} other{Type at least {count} characters to search.}}'**
  String typeAtLeastChars(int count);

  /// No description provided for @otpServerError.
  ///
  /// In en, this message translates to:
  /// **'Something went wrong on our side. Please try again in a moment.'**
  String get otpServerError;

  /// No description provided for @privacyIntro.
  ///
  /// In en, this message translates to:
  /// **'Control who sees your personal information and activity across the network.'**
  String get privacyIntro;

  /// No description provided for @restoreIntro.
  ///
  /// In en, this message translates to:
  /// **'We’ll send a 6-digit code. Your workspaces and chats come back exactly as you left them.'**
  String get restoreIntro;

  /// No description provided for @taskHasNoPoints.
  ///
  /// In en, this message translates to:
  /// **'This task has no points set, so a score can’t be submitted until it has points.'**
  String get taskHasNoPoints;

  /// No description provided for @deleteTaskBody.
  ///
  /// In en, this message translates to:
  /// **'This action cannot be undone. The task and its comments will be removed.'**
  String get deleteTaskBody;

  /// No description provided for @deleteForMeBody.
  ///
  /// In en, this message translates to:
  /// **'Removes it from your chat history on this device only. Other participants still see it.'**
  String get deleteForMeBody;

  /// No description provided for @cropAreaLabel.
  ///
  /// In en, this message translates to:
  /// **'Photo crop area. Drag to move the photo, pinch to zoom.'**
  String get cropAreaLabel;

  /// No description provided for @noFavouritesYet.
  ///
  /// In en, this message translates to:
  /// **'No favourites yet.\nLong-press any sticker and tap “Add to favourites”.'**
  String get noFavouritesYet;

  /// No description provided for @failedToLoadConversationMessages.
  ///
  /// In en, this message translates to:
  /// **'Couldn’t load the messages.'**
  String get failedToLoadConversationMessages;

  /// No description provided for @chatError.
  ///
  /// In en, this message translates to:
  /// **'Chat error'**
  String get chatError;

  /// No description provided for @theMessageCouldNotBeDeleted.
  ///
  /// In en, this message translates to:
  /// **'The message could not be deleted.'**
  String get theMessageCouldNotBeDeleted;

  /// No description provided for @sendRefusedNotMember.
  ///
  /// In en, this message translates to:
  /// **'You can’t send messages in this chat. You may no longer be a member.'**
  String get sendRefusedNotMember;

  /// No description provided for @sendRefusedChatGone.
  ///
  /// In en, this message translates to:
  /// **'Not sent. This chat no longer exists.'**
  String get sendRefusedChatGone;

  /// No description provided for @couldNotSendTheMessage.
  ///
  /// In en, this message translates to:
  /// **'Could not send the message.'**
  String get couldNotSendTheMessage;

  /// No description provided for @addedToFavourites.
  ///
  /// In en, this message translates to:
  /// **'Added to favourites.'**
  String get addedToFavourites;

  /// No description provided for @removedFromFavourites.
  ///
  /// In en, this message translates to:
  /// **'Removed from favourites.'**
  String get removedFromFavourites;

  /// No description provided for @attachment.
  ///
  /// In en, this message translates to:
  /// **'Attachment'**
  String get attachment;

  /// No description provided for @couldNotSendTheFile.
  ///
  /// In en, this message translates to:
  /// **'Could not send the file.'**
  String get couldNotSendTheFile;

  /// No description provided for @video.
  ///
  /// In en, this message translates to:
  /// **'Video'**
  String get video;

  /// No description provided for @couldNotOpenTheVideo.
  ///
  /// In en, this message translates to:
  /// **'Could not open the video.'**
  String get couldNotOpenTheVideo;

  /// No description provided for @couldNotSendTheVoiceMessage.
  ///
  /// In en, this message translates to:
  /// **'Could not send the voice message.'**
  String get couldNotSendTheVoiceMessage;

  /// No description provided for @today.
  ///
  /// In en, this message translates to:
  /// **'Today'**
  String get today;

  /// No description provided for @selectAction.
  ///
  /// In en, this message translates to:
  /// **'Select'**
  String get selectAction;

  /// No description provided for @messageMenu.
  ///
  /// In en, this message translates to:
  /// **'Message actions'**
  String get messageMenu;

  /// No description provided for @closeSelection.
  ///
  /// In en, this message translates to:
  /// **'Close selection'**
  String get closeSelection;

  /// No description provided for @startTheConversation.
  ///
  /// In en, this message translates to:
  /// **'Start the conversation'**
  String get startTheConversation;

  /// No description provided for @checkingForMessages.
  ///
  /// In en, this message translates to:
  /// **'Checking for messages…'**
  String get checkingForMessages;

  /// No description provided for @noMessagesYetPickAStarter.
  ///
  /// In en, this message translates to:
  /// **'No messages yet. Pick a starter or write your own.'**
  String get noMessagesYetPickAStarter;

  /// No description provided for @conversation.
  ///
  /// In en, this message translates to:
  /// **'Conversation'**
  String get conversation;

  /// No description provided for @unknownSender.
  ///
  /// In en, this message translates to:
  /// **'Unknown sender'**
  String get unknownSender;

  /// No description provided for @deleteUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Delete unavailable'**
  String get deleteUnavailable;

  /// No description provided for @messageIsNotSentYet.
  ///
  /// In en, this message translates to:
  /// **'Message is not sent yet'**
  String get messageIsNotSentYet;

  /// No description provided for @removeFromFavourites.
  ///
  /// In en, this message translates to:
  /// **'Remove from favourites'**
  String get removeFromFavourites;

  /// No description provided for @addToFavourites.
  ///
  /// In en, this message translates to:
  /// **'Add to favourites'**
  String get addToFavourites;

  /// No description provided for @uploadFailed.
  ///
  /// In en, this message translates to:
  /// **'Upload failed'**
  String get uploadFailed;

  /// No description provided for @notSent.
  ///
  /// In en, this message translates to:
  /// **'Not sent'**
  String get notSent;

  /// No description provided for @repliedMessage.
  ///
  /// In en, this message translates to:
  /// **'Replied message'**
  String get repliedMessage;

  /// No description provided for @photoUnavailableTapToRetry.
  ///
  /// In en, this message translates to:
  /// **'Photo unavailable · Tap to retry'**
  String get photoUnavailableTapToRetry;

  /// No description provided for @preparingPhoto.
  ///
  /// In en, this message translates to:
  /// **'Preparing photo…'**
  String get preparingPhoto;

  /// No description provided for @loadingPhoto.
  ///
  /// In en, this message translates to:
  /// **'Loading photo…'**
  String get loadingPhoto;

  /// No description provided for @photoUploadFailed.
  ///
  /// In en, this message translates to:
  /// **'Photo upload failed'**
  String get photoUploadFailed;

  /// No description provided for @uploadingPhoto.
  ///
  /// In en, this message translates to:
  /// **'Uploading photo…'**
  String get uploadingPhoto;

  /// No description provided for @documentUploadFailed.
  ///
  /// In en, this message translates to:
  /// **'Document upload failed'**
  String get documentUploadFailed;

  /// No description provided for @uploadingDocument.
  ///
  /// In en, this message translates to:
  /// **'Uploading document...'**
  String get uploadingDocument;

  /// No description provided for @pauseVoiceMessage.
  ///
  /// In en, this message translates to:
  /// **'Pause voice message'**
  String get pauseVoiceMessage;

  /// No description provided for @playVoiceMessage.
  ///
  /// In en, this message translates to:
  /// **'Play voice message'**
  String get playVoiceMessage;

  /// No description provided for @voiceUploadFailed.
  ///
  /// In en, this message translates to:
  /// **'Voice upload failed'**
  String get voiceUploadFailed;

  /// No description provided for @preparingVoiceUpload.
  ///
  /// In en, this message translates to:
  /// **'Preparing voice upload...'**
  String get preparingVoiceUpload;

  /// No description provided for @videoUploadFailed.
  ///
  /// In en, this message translates to:
  /// **'Video upload failed'**
  String get videoUploadFailed;

  /// No description provided for @uploadingVideo.
  ///
  /// In en, this message translates to:
  /// **'Uploading video...'**
  String get uploadingVideo;

  /// No description provided for @member.
  ///
  /// In en, this message translates to:
  /// **'Member'**
  String get member;

  /// No description provided for @couldNotOpenFile.
  ///
  /// In en, this message translates to:
  /// **'Could not open file.'**
  String get couldNotOpenFile;

  /// No description provided for @failedToDownloadFile.
  ///
  /// In en, this message translates to:
  /// **'Couldn’t download the file.'**
  String get failedToDownloadFile;

  /// No description provided for @groupMedia.
  ///
  /// In en, this message translates to:
  /// **'Group media'**
  String get groupMedia;

  /// No description provided for @trySearchingWithADifferentTerm.
  ///
  /// In en, this message translates to:
  /// **'Try searching with a different term'**
  String get trySearchingWithADifferentTerm;

  /// No description provided for @stickersSentInThisChatWill.
  ///
  /// In en, this message translates to:
  /// **'Stickers sent in this chat will appear here.'**
  String get stickersSentInThisChatWill;

  /// No description provided for @photosAndVideosSentInThis.
  ///
  /// In en, this message translates to:
  /// **'Photos and videos sent in this chat will appear here.'**
  String get photosAndVideosSentInThis;

  /// No description provided for @noMatchingDocuments.
  ///
  /// In en, this message translates to:
  /// **'No matching documents'**
  String get noMatchingDocuments;

  /// No description provided for @noDocumentsSharedYet.
  ///
  /// In en, this message translates to:
  /// **'No documents shared yet'**
  String get noDocumentsSharedYet;

  /// No description provided for @pdfsSpreadsheetsAndFilesSentIn.
  ///
  /// In en, this message translates to:
  /// **'PDFs, spreadsheets, and files sent in this chat will appear here.'**
  String get pdfsSpreadsheetsAndFilesSentIn;

  /// No description provided for @noMatchingLinks.
  ///
  /// In en, this message translates to:
  /// **'No matching links'**
  String get noMatchingLinks;

  /// No description provided for @noLinksSharedYet.
  ///
  /// In en, this message translates to:
  /// **'No links shared yet'**
  String get noLinksSharedYet;

  /// No description provided for @webLinksAndUrlsSentIn.
  ///
  /// In en, this message translates to:
  /// **'Web links and URLs sent in this chat will appear here.'**
  String get webLinksAndUrlsSentIn;

  /// No description provided for @contact.
  ///
  /// In en, this message translates to:
  /// **'Contact'**
  String get contact;

  /// No description provided for @couldNotLoadConversationDetails.
  ///
  /// In en, this message translates to:
  /// **'Could not load conversation details.'**
  String get couldNotLoadConversationDetails;

  /// No description provided for @sharedMedia.
  ///
  /// In en, this message translates to:
  /// **'Shared media'**
  String get sharedMedia;

  /// No description provided for @couldNotUpdateTheConversation.
  ///
  /// In en, this message translates to:
  /// **'Could not update the conversation.'**
  String get couldNotUpdateTheConversation;

  /// No description provided for @couldNotRemoveTheMember.
  ///
  /// In en, this message translates to:
  /// **'Could not remove the member.'**
  String get couldNotRemoveTheMember;

  /// No description provided for @couldNotChangeTheRole.
  ///
  /// In en, this message translates to:
  /// **'Could not change the role.'**
  String get couldNotChangeTheRole;

  /// No description provided for @couldNotDeleteTheConversation.
  ///
  /// In en, this message translates to:
  /// **'Could not delete the conversation.'**
  String get couldNotDeleteTheConversation;

  /// No description provided for @notAvailableOffline.
  ///
  /// In en, this message translates to:
  /// **'Not available offline'**
  String get notAvailableOffline;

  /// No description provided for @sharedStickers.
  ///
  /// In en, this message translates to:
  /// **'Shared stickers'**
  String get sharedStickers;

  /// No description provided for @mediaLinksAndDocs.
  ///
  /// In en, this message translates to:
  /// **'Media, links and docs'**
  String get mediaLinksAndDocs;

  /// No description provided for @deletingRemovesThisConversationAndIts.
  ///
  /// In en, this message translates to:
  /// **'Deleting removes this conversation and its messages for all members.'**
  String get deletingRemovesThisConversationAndIts;

  /// No description provided for @deleteThisDirectConversationForBoth.
  ///
  /// In en, this message translates to:
  /// **'Delete this direct conversation for both people.'**
  String get deleteThisDirectConversationForBoth;

  /// No description provided for @deleteConversation2.
  ///
  /// In en, this message translates to:
  /// **'Delete conversation'**
  String get deleteConversation2;

  /// No description provided for @noDueDate.
  ///
  /// In en, this message translates to:
  /// **'No due date'**
  String get noDueDate;

  /// No description provided for @noDeadline.
  ///
  /// In en, this message translates to:
  /// **'No deadline'**
  String get noDeadline;

  /// No description provided for @noDescriptionProvidedForThisTask.
  ///
  /// In en, this message translates to:
  /// **'No description provided for this task.'**
  String get noDescriptionProvidedForThisTask;

  /// No description provided for @thisTaskIsAlreadyDelivered2.
  ///
  /// In en, this message translates to:
  /// **'This task is already published.'**
  String get thisTaskIsAlreadyDelivered2;

  /// No description provided for @readyToShare.
  ///
  /// In en, this message translates to:
  /// **'Ready to share?'**
  String get readyToShare;

  /// No description provided for @membersCanSeeItAndSubmit.
  ///
  /// In en, this message translates to:
  /// **'Members can see it and submit their work.'**
  String get membersCanSeeItAndSubmit;

  /// No description provided for @membersCanTSeeThisTask.
  ///
  /// In en, this message translates to:
  /// **'Members can’t see this task until you publish it.'**
  String get membersCanTSeeThisTask;

  /// No description provided for @file.
  ///
  /// In en, this message translates to:
  /// **'File'**
  String get file;

  /// No description provided for @submitTask.
  ///
  /// In en, this message translates to:
  /// **'Submit task'**
  String get submitTask;

  /// No description provided for @resubmitSubmission.
  ///
  /// In en, this message translates to:
  /// **'Resubmit Submission'**
  String get resubmitSubmission;

  /// No description provided for @submitSubmission.
  ///
  /// In en, this message translates to:
  /// **'Submit Submission'**
  String get submitSubmission;

  /// No description provided for @submissionResubmitted.
  ///
  /// In en, this message translates to:
  /// **'Submission resubmitted.'**
  String get submissionResubmitted;

  /// No description provided for @submissionSubmitted.
  ///
  /// In en, this message translates to:
  /// **'Submission submitted.'**
  String get submissionSubmitted;

  /// No description provided for @student.
  ///
  /// In en, this message translates to:
  /// **'Member'**
  String get student;

  /// No description provided for @taskDetails2.
  ///
  /// In en, this message translates to:
  /// **'Task Details'**
  String get taskDetails2;

  /// No description provided for @noSubmissionTime.
  ///
  /// In en, this message translates to:
  /// **'No submission time'**
  String get noSubmissionTime;

  /// No description provided for @gradeSubmission2.
  ///
  /// In en, this message translates to:
  /// **'Review submission'**
  String get gradeSubmission2;

  /// No description provided for @submitTask2.
  ///
  /// In en, this message translates to:
  /// **'Submit Task'**
  String get submitTask2;

  /// No description provided for @resubmitUpdateSubmission.
  ///
  /// In en, this message translates to:
  /// **'Resubmit / Update Submission'**
  String get resubmitUpdateSubmission;

  /// No description provided for @resubmit.
  ///
  /// In en, this message translates to:
  /// **'Resubmit'**
  String get resubmit;

  /// No description provided for @submit.
  ///
  /// In en, this message translates to:
  /// **'Submit'**
  String get submit;

  /// No description provided for @updateYourSubmittedWorkBeforeThe.
  ///
  /// In en, this message translates to:
  /// **'Update your submitted work before the deadline.'**
  String get updateYourSubmittedWorkBeforeThe;

  /// No description provided for @newLabel.
  ///
  /// In en, this message translates to:
  /// **'New'**
  String get newLabel;

  /// No description provided for @submittedFile.
  ///
  /// In en, this message translates to:
  /// **'Submitted file'**
  String get submittedFile;

  /// No description provided for @manageWorkspaceDeliverables.
  ///
  /// In en, this message translates to:
  /// **'Manage the workspace’s tasks.'**
  String get manageWorkspaceDeliverables;

  /// No description provided for @viewAndSubmitYourDeliverables.
  ///
  /// In en, this message translates to:
  /// **'See your tasks and hand in your work.'**
  String get viewAndSubmitYourDeliverables;

  /// No description provided for @noDrafts.
  ///
  /// In en, this message translates to:
  /// **'No drafts'**
  String get noDrafts;

  /// No description provided for @allCaughtUp2.
  ///
  /// In en, this message translates to:
  /// **'All caught up'**
  String get allCaughtUp2;

  /// No description provided for @newTasksStayHereUntilYou.
  ///
  /// In en, this message translates to:
  /// **'New tasks stay here until you publish them.'**
  String get newTasksStayHereUntilYou;

  /// No description provided for @noPendingTasksForYouRight.
  ///
  /// In en, this message translates to:
  /// **'No pending tasks for you right now.'**
  String get noPendingTasksForYouRight;

  /// No description provided for @noTasksYet.
  ///
  /// In en, this message translates to:
  /// **'No tasks yet'**
  String get noTasksYet;

  /// No description provided for @nothingHereYet.
  ///
  /// In en, this message translates to:
  /// **'Nothing here yet'**
  String get nothingHereYet;

  /// No description provided for @createYourFirstTaskToGet.
  ///
  /// In en, this message translates to:
  /// **'Create your first task to get started.'**
  String get createYourFirstTaskToGet;

  /// No description provided for @tasksYouHaveSubmittedWillAppear.
  ///
  /// In en, this message translates to:
  /// **'Tasks you have submitted will appear here.'**
  String get tasksYouHaveSubmittedWillAppear;

  /// No description provided for @tasksYourInstructorPublishesWillAppear.
  ///
  /// In en, this message translates to:
  /// **'Tasks your managers publish will appear here.'**
  String get tasksYourInstructorPublishesWillAppear;

  /// No description provided for @task.
  ///
  /// In en, this message translates to:
  /// **'Task'**
  String get task;

  /// No description provided for @couldNotSaveTheWorkspaceChanges.
  ///
  /// In en, this message translates to:
  /// **'Could not save the workspace changes.'**
  String get couldNotSaveTheWorkspaceChanges;

  /// No description provided for @restoreWorkspace.
  ///
  /// In en, this message translates to:
  /// **'Restore Workspace'**
  String get restoreWorkspace;

  /// No description provided for @archiveWorkspace.
  ///
  /// In en, this message translates to:
  /// **'Archive Workspace'**
  String get archiveWorkspace;

  /// No description provided for @restoreThisWorkspaceSoMembersCan.
  ///
  /// In en, this message translates to:
  /// **'Restore this workspace so members can see it again?'**
  String get restoreThisWorkspaceSoMembersCan;

  /// No description provided for @archivedWorkspacesAreHiddenFromThe.
  ///
  /// In en, this message translates to:
  /// **'Archived workspaces are hidden from the Active list. You can restore them later.'**
  String get archivedWorkspacesAreHiddenFromThe;

  /// No description provided for @restore.
  ///
  /// In en, this message translates to:
  /// **'Restore'**
  String get restore;

  /// No description provided for @archive.
  ///
  /// In en, this message translates to:
  /// **'Archive'**
  String get archive;

  /// No description provided for @ifYouAreTheLastAdmin.
  ///
  /// In en, this message translates to:
  /// **'If you’re the only admin, make someone else an admin before leaving.'**
  String get ifYouAreTheLastAdmin;

  /// No description provided for @restoreWorkspace2.
  ///
  /// In en, this message translates to:
  /// **'Restore workspace'**
  String get restoreWorkspace2;

  /// No description provided for @archiveWorkspace2.
  ///
  /// In en, this message translates to:
  /// **'Archive workspace'**
  String get archiveWorkspace2;

  /// No description provided for @showItInTheActiveList.
  ///
  /// In en, this message translates to:
  /// **'Show it in the Active list again.'**
  String get showItInTheActiveList;

  /// No description provided for @hiddenFromActiveRestoreItAny.
  ///
  /// In en, this message translates to:
  /// **'Hidden from Active. Restore it any time.'**
  String get hiddenFromActiveRestoreItAny;

  /// No description provided for @regrade.
  ///
  /// In en, this message translates to:
  /// **'Review again'**
  String get regrade;

  /// No description provided for @couldNotCreateTheConversation.
  ///
  /// In en, this message translates to:
  /// **'Could not create the conversation.'**
  String get couldNotCreateTheConversation;

  /// No description provided for @titleIsRequired.
  ///
  /// In en, this message translates to:
  /// **'Title is required.'**
  String get titleIsRequired;

  /// No description provided for @selectOneUser.
  ///
  /// In en, this message translates to:
  /// **'Select one user'**
  String get selectOneUser;

  /// No description provided for @selectAtLeastTwoUsers.
  ///
  /// In en, this message translates to:
  /// **'Select at least two users'**
  String get selectAtLeastTwoUsers;

  /// No description provided for @searchForAUserToAdd.
  ///
  /// In en, this message translates to:
  /// **'Search for a user to add.'**
  String get searchForAUserToAdd;

  /// No description provided for @noUsersFound.
  ///
  /// In en, this message translates to:
  /// **'No users found.'**
  String get noUsersFound;

  /// No description provided for @admin.
  ///
  /// In en, this message translates to:
  /// **'Admin'**
  String get admin;

  /// No description provided for @moderator.
  ///
  /// In en, this message translates to:
  /// **'Moderator'**
  String get moderator;

  /// No description provided for @staff.
  ///
  /// In en, this message translates to:
  /// **'Staff'**
  String get staff;

  /// No description provided for @workspaceAnnouncements.
  ///
  /// In en, this message translates to:
  /// **'Workspace announcements'**
  String get workspaceAnnouncements;

  /// No description provided for @pickADeadlineTime.
  ///
  /// In en, this message translates to:
  /// **'Pick a deadline time'**
  String get pickADeadlineTime;

  /// No description provided for @uploadedTapToOpen.
  ///
  /// In en, this message translates to:
  /// **'Uploaded · Tap to open'**
  String get uploadedTapToOpen;

  /// No description provided for @tooManyAttemptsPleaseWaitA.
  ///
  /// In en, this message translates to:
  /// **'Too many attempts. Please wait a moment and try again.'**
  String get tooManyAttemptsPleaseWaitA;

  /// No description provided for @thisCodeHasExpiredRequestA.
  ///
  /// In en, this message translates to:
  /// **'This code has expired. Request a new one below.'**
  String get thisCodeHasExpiredRequestA;

  /// No description provided for @tooManyIncorrectAttemptsRequestA.
  ///
  /// In en, this message translates to:
  /// **'Too many incorrect attempts. Request a new code below.'**
  String get tooManyIncorrectAttemptsRequestA;

  /// No description provided for @pleaseWaitALittleBeforeRequesting.
  ///
  /// In en, this message translates to:
  /// **'Please wait a little before requesting another code.'**
  String get pleaseWaitALittleBeforeRequesting;

  /// No description provided for @noStickersHereYet.
  ///
  /// In en, this message translates to:
  /// **'No stickers here yet.'**
  String get noStickersHereYet;

  /// No description provided for @editAnnouncement.
  ///
  /// In en, this message translates to:
  /// **'Edit announcement'**
  String get editAnnouncement;

  /// No description provided for @postAnnouncement.
  ///
  /// In en, this message translates to:
  /// **'Post announcement'**
  String get postAnnouncement;

  /// No description provided for @couldNotSearchUsers.
  ///
  /// In en, this message translates to:
  /// **'Could not search users.'**
  String get couldNotSearchUsers;

  /// No description provided for @alreadyAMember.
  ///
  /// In en, this message translates to:
  /// **'Already a member'**
  String get alreadyAMember;

  /// No description provided for @applyFraming.
  ///
  /// In en, this message translates to:
  /// **'Apply framing'**
  String get applyFraming;

  /// No description provided for @couldNotSaveThePackTry.
  ///
  /// In en, this message translates to:
  /// **'Could not save the pack. Try again.'**
  String get couldNotSaveThePackTry;

  /// No description provided for @active.
  ///
  /// In en, this message translates to:
  /// **'Active'**
  String get active;

  /// No description provided for @searchByNameOrInstructor.
  ///
  /// In en, this message translates to:
  /// **'Search by name or manager'**
  String get searchByNameOrInstructor;

  /// No description provided for @uploadingPhoto2.
  ///
  /// In en, this message translates to:
  /// **'Uploading photo...'**
  String get uploadingPhoto2;

  /// No description provided for @tapThePhotoToChangeIt.
  ///
  /// In en, this message translates to:
  /// **'Tap the photo to change it'**
  String get tapThePhotoToChangeIt;

  /// No description provided for @selectDate.
  ///
  /// In en, this message translates to:
  /// **'Select date'**
  String get selectDate;

  /// No description provided for @newUser.
  ///
  /// In en, this message translates to:
  /// **'New User'**
  String get newUser;

  /// No description provided for @noBioYet.
  ///
  /// In en, this message translates to:
  /// **'No bio yet.'**
  String get noBioYet;

  /// No description provided for @welcome.
  ///
  /// In en, this message translates to:
  /// **'Welcome'**
  String get welcome;

  /// No description provided for @confirmAccount.
  ///
  /// In en, this message translates to:
  /// **'Confirm account'**
  String get confirmAccount;

  /// No description provided for @confirmingThisCodeWillPermanentlyDelete.
  ///
  /// In en, this message translates to:
  /// **'Confirming this code will permanently delete your account.'**
  String get confirmingThisCodeWillPermanentlyDelete;

  /// No description provided for @noMessagesYet.
  ///
  /// In en, this message translates to:
  /// **'No messages yet'**
  String get noMessagesYet;

  /// No description provided for @top.
  ///
  /// In en, this message translates to:
  /// **'Top'**
  String get top;

  /// No description provided for @bottom.
  ///
  /// In en, this message translates to:
  /// **'Bottom'**
  String get bottom;

  /// No description provided for @visEveryone.
  ///
  /// In en, this message translates to:
  /// **'Everyone'**
  String get visEveryone;

  /// No description provided for @visFriends.
  ///
  /// In en, this message translates to:
  /// **'Friends'**
  String get visFriends;

  /// No description provided for @visContacts.
  ///
  /// In en, this message translates to:
  /// **'Contacts'**
  String get visContacts;

  /// No description provided for @visNobody.
  ///
  /// In en, this message translates to:
  /// **'Nobody'**
  String get visNobody;

  /// No description provided for @tickPending.
  ///
  /// In en, this message translates to:
  /// **'Pending'**
  String get tickPending;

  /// No description provided for @tickSent.
  ///
  /// In en, this message translates to:
  /// **'Sent'**
  String get tickSent;

  /// No description provided for @tickDelivered.
  ///
  /// In en, this message translates to:
  /// **'Delivered'**
  String get tickDelivered;

  /// No description provided for @tickRead.
  ///
  /// In en, this message translates to:
  /// **'Read'**
  String get tickRead;

  /// No description provided for @tickFailed.
  ///
  /// In en, this message translates to:
  /// **'Send failed'**
  String get tickFailed;

  /// No description provided for @enterSixDigitCode.
  ///
  /// In en, this message translates to:
  /// **'Please enter the 6-digit verification code.'**
  String get enterSixDigitCode;

  /// No description provided for @enterYourEmail.
  ///
  /// In en, this message translates to:
  /// **'Please enter your email.'**
  String get enterYourEmail;

  /// No description provided for @enterUniversityEmail.
  ///
  /// In en, this message translates to:
  /// **'Please enter your work email.'**
  String get enterUniversityEmail;

  /// No description provided for @commentsHeader.
  ///
  /// In en, this message translates to:
  /// **'Comments ({count})'**
  String commentsHeader(int count);

  /// No description provided for @sayHiTo.
  ///
  /// In en, this message translates to:
  /// **'Say hi to {name}'**
  String sayHiTo(String name);

  /// No description provided for @removeFromConversation.
  ///
  /// In en, this message translates to:
  /// **'Remove {name} from this conversation?'**
  String removeFromConversation(String name);

  /// No description provided for @removeFromWorkspace.
  ///
  /// In en, this message translates to:
  /// **'Remove {name} from this workspace?'**
  String removeFromWorkspace(String name);

  /// No description provided for @linkCopied.
  ///
  /// In en, this message translates to:
  /// **'Link copied to clipboard'**
  String get linkCopied;

  /// No description provided for @noUserWithEmail.
  ///
  /// In en, this message translates to:
  /// **'No user found with that email address.'**
  String get noUserWithEmail;

  /// No description provided for @searching.
  ///
  /// In en, this message translates to:
  /// **'Searching…'**
  String get searching;

  /// No description provided for @replyingToMessage.
  ///
  /// In en, this message translates to:
  /// **'Replying to message'**
  String get replyingToMessage;

  /// No description provided for @replyingTo.
  ///
  /// In en, this message translates to:
  /// **'Replying to {name}'**
  String replyingTo(String name);

  /// No description provided for @language.
  ///
  /// In en, this message translates to:
  /// **'Language'**
  String get language;

  /// No description provided for @languageSystem.
  ///
  /// In en, this message translates to:
  /// **'Phone’s language'**
  String get languageSystem;

  /// No description provided for @languageSystemCaption.
  ///
  /// In en, this message translates to:
  /// **'Arabic or English, as your phone is set'**
  String get languageSystemCaption;

  /// No description provided for @languageEnglish.
  ///
  /// In en, this message translates to:
  /// **'English'**
  String get languageEnglish;

  /// No description provided for @languageArabic.
  ///
  /// In en, this message translates to:
  /// **'العربية'**
  String get languageArabic;

  /// No description provided for @viewProfile.
  ///
  /// In en, this message translates to:
  /// **'View profile'**
  String get viewProfile;

  /// No description provided for @messagePerson.
  ///
  /// In en, this message translates to:
  /// **'Message {name}'**
  String messagePerson(String name);

  /// No description provided for @openYourChat.
  ///
  /// In en, this message translates to:
  /// **'Open your chat'**
  String get openYourChat;

  /// No description provided for @startPrivateChat.
  ///
  /// In en, this message translates to:
  /// **'Start a private chat'**
  String get startPrivateChat;

  /// No description provided for @openingChat.
  ///
  /// In en, this message translates to:
  /// **'Opening chat…'**
  String get openingChat;

  /// No description provided for @couldNotOpenTheChat.
  ///
  /// In en, this message translates to:
  /// **'Could not open the chat. Try again.'**
  String get couldNotOpenTheChat;

  /// No description provided for @newDirectChat.
  ///
  /// In en, this message translates to:
  /// **'New direct chat'**
  String get newDirectChat;

  /// No description provided for @newGroupChat.
  ///
  /// In en, this message translates to:
  /// **'New group'**
  String get newGroupChat;

  /// No description provided for @directChatCaption.
  ///
  /// In en, this message translates to:
  /// **'Chat one-to-one with someone'**
  String get directChatCaption;

  /// No description provided for @groupChatCaption.
  ///
  /// In en, this message translates to:
  /// **'Create a group and add people'**
  String get groupChatCaption;

  /// No description provided for @switchToLightMode.
  ///
  /// In en, this message translates to:
  /// **'Switch to light mode'**
  String get switchToLightMode;

  /// No description provided for @switchToDarkMode.
  ///
  /// In en, this message translates to:
  /// **'Switch to dark mode'**
  String get switchToDarkMode;

  /// No description provided for @welcomeBackTitle.
  ///
  /// In en, this message translates to:
  /// **'Welcome back'**
  String get welcomeBackTitle;

  /// No description provided for @signInSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Enter your work email. We’ll send you a one-time code, no password needed.'**
  String get signInSubtitle;

  /// No description provided for @deactivatedByMistake.
  ///
  /// In en, this message translates to:
  /// **'Deactivated your account by mistake?'**
  String get deactivatedByMistake;

  /// No description provided for @verifyEmailTitle.
  ///
  /// In en, this message translates to:
  /// **'Check your email'**
  String get verifyEmailTitle;

  /// No description provided for @confirmDeletionTitle.
  ///
  /// In en, this message translates to:
  /// **'Confirm account deletion'**
  String get confirmDeletionTitle;

  /// No description provided for @confirmRestoreTitle.
  ///
  /// In en, this message translates to:
  /// **'Confirm account restore'**
  String get confirmRestoreTitle;

  /// No description provided for @restoreAccountTitle.
  ///
  /// In en, this message translates to:
  /// **'Restore your account'**
  String get restoreAccountTitle;

  /// No description provided for @howSignInWorks.
  ///
  /// In en, this message translates to:
  /// **'How sign-in works'**
  String get howSignInWorks;

  /// No description provided for @signInHelpStep1.
  ///
  /// In en, this message translates to:
  /// **'Enter your work email address.'**
  String get signInHelpStep1;

  /// No description provided for @signInHelpStep2.
  ///
  /// In en, this message translates to:
  /// **'We email you a one-time code. It expires after a few minutes.'**
  String get signInHelpStep2;

  /// No description provided for @signInHelpStep3.
  ///
  /// In en, this message translates to:
  /// **'Type the code to sign in. There is no password to remember.'**
  String get signInHelpStep3;

  /// No description provided for @signInHelpNoEmail.
  ///
  /// In en, this message translates to:
  /// **'No email? Check your spam folder, then use Resend code.'**
  String get signInHelpNoEmail;

  /// No description provided for @gotIt.
  ///
  /// In en, this message translates to:
  /// **'Got it'**
  String get gotIt;

  /// No description provided for @sendMessage.
  ///
  /// In en, this message translates to:
  /// **'Send message'**
  String get sendMessage;

  /// No description provided for @recordVoiceMessage.
  ///
  /// In en, this message translates to:
  /// **'Record voice message'**
  String get recordVoiceMessage;

  /// No description provided for @previousMatch.
  ///
  /// In en, this message translates to:
  /// **'Previous match'**
  String get previousMatch;

  /// No description provided for @nextMatch.
  ///
  /// In en, this message translates to:
  /// **'Next match'**
  String get nextMatch;

  /// No description provided for @tapToOpen.
  ///
  /// In en, this message translates to:
  /// **'Tap to open'**
  String get tapToOpen;

  /// No description provided for @savedToPath.
  ///
  /// In en, this message translates to:
  /// **'Saved to {path}'**
  String savedToPath(String path);

  /// No description provided for @appearance.
  ///
  /// In en, this message translates to:
  /// **'Appearance'**
  String get appearance;

  /// No description provided for @appearanceSystem.
  ///
  /// In en, this message translates to:
  /// **'Same as phone'**
  String get appearanceSystem;

  /// No description provided for @appearanceSystemCaption.
  ///
  /// In en, this message translates to:
  /// **'Switches with your phone’s light or dark setting'**
  String get appearanceSystemCaption;

  /// No description provided for @appearanceLight.
  ///
  /// In en, this message translates to:
  /// **'Light'**
  String get appearanceLight;

  /// No description provided for @appearanceDark.
  ///
  /// In en, this message translates to:
  /// **'Dark'**
  String get appearanceDark;

  /// No description provided for @upNext.
  ///
  /// In en, this message translates to:
  /// **'Up next'**
  String get upNext;

  /// No description provided for @comingUp.
  ///
  /// In en, this message translates to:
  /// **'Coming up'**
  String get comingUp;

  /// No description provided for @getStartedTitle.
  ///
  /// In en, this message translates to:
  /// **'Start with your first workspace'**
  String get getStartedTitle;

  /// No description provided for @getStartedBody.
  ///
  /// In en, this message translates to:
  /// **'A workspace admin can give you a code to join their team. You can also create a workspace for your own team or project.'**
  String get getStartedBody;

  /// No description provided for @joinWithCode.
  ///
  /// In en, this message translates to:
  /// **'Join with a code'**
  String get joinWithCode;

  /// No description provided for @createAWorkspace.
  ///
  /// In en, this message translates to:
  /// **'Create a workspace'**
  String get createAWorkspace;

  /// No description provided for @homeAllClearBody.
  ///
  /// In en, this message translates to:
  /// **'Nothing is due. New tasks from your workspaces will show up here.'**
  String get homeAllClearBody;

  /// No description provided for @addWorkspaceFab.
  ///
  /// In en, this message translates to:
  /// **'Add workspace'**
  String get addWorkspaceFab;

  /// No description provided for @newChatFab.
  ///
  /// In en, this message translates to:
  /// **'New chat'**
  String get newChatFab;

  /// No description provided for @filterUnread.
  ///
  /// In en, this message translates to:
  /// **'Unread'**
  String get filterUnread;

  /// No description provided for @filterGroups.
  ///
  /// In en, this message translates to:
  /// **'Groups'**
  String get filterGroups;

  /// No description provided for @chatFilters.
  ///
  /// In en, this message translates to:
  /// **'Conversation filters'**
  String get chatFilters;

  /// No description provided for @noChatsYetTitle.
  ///
  /// In en, this message translates to:
  /// **'No chats yet'**
  String get noChatsYetTitle;

  /// No description provided for @noChatsYetBody.
  ///
  /// In en, this message translates to:
  /// **'Message a colleague, or start a group for your team.'**
  String get noChatsYetBody;

  /// No description provided for @startAChat.
  ///
  /// In en, this message translates to:
  /// **'Start a chat'**
  String get startAChat;

  /// No description provided for @noUnreadChats.
  ///
  /// In en, this message translates to:
  /// **'You’ve read everything'**
  String get noUnreadChats;

  /// No description provided for @clearFilters.
  ///
  /// In en, this message translates to:
  /// **'Show all chats'**
  String get clearFilters;

  /// No description provided for @inThisWorkspace.
  ///
  /// In en, this message translates to:
  /// **'In this workspace'**
  String get inThisWorkspace;

  /// No description provided for @nothingDueHere.
  ///
  /// In en, this message translates to:
  /// **'Nothing due here right now'**
  String get nothingDueHere;

  /// No description provided for @openTasksSection.
  ///
  /// In en, this message translates to:
  /// **'Open tasks'**
  String get openTasksSection;

  /// No description provided for @noOpenTasksStaff.
  ///
  /// In en, this message translates to:
  /// **'No published tasks are open. Create one from Tasks.'**
  String get noOpenTasksStaff;

  /// No description provided for @didNotReceiveCode.
  ///
  /// In en, this message translates to:
  /// **'Didn\'t receive the code?'**
  String get didNotReceiveCode;

  /// No description provided for @resendCodeIn.
  ///
  /// In en, this message translates to:
  /// **'Resend code in {time}'**
  String resendCodeIn(String time);

  /// No description provided for @newAnnouncement.
  ///
  /// In en, this message translates to:
  /// **'New announcement'**
  String get newAnnouncement;

  /// No description provided for @inviteCode.
  ///
  /// In en, this message translates to:
  /// **'Invite code'**
  String get inviteCode;

  /// No description provided for @sectionOverview.
  ///
  /// In en, this message translates to:
  /// **'Overview'**
  String get sectionOverview;

  /// No description provided for @workspaceSections.
  ///
  /// In en, this message translates to:
  /// **'Workspace sections'**
  String get workspaceSections;

  /// No description provided for @peopleSection.
  ///
  /// In en, this message translates to:
  /// **'People'**
  String get peopleSection;

  /// No description provided for @seeEveryone.
  ///
  /// In en, this message translates to:
  /// **'See everyone'**
  String get seeEveryone;

  /// No description provided for @instructorsSection.
  ///
  /// In en, this message translates to:
  /// **'Managers'**
  String get instructorsSection;

  /// No description provided for @studentsSection.
  ///
  /// In en, this message translates to:
  /// **'Members'**
  String get studentsSection;

  /// No description provided for @searchMembers.
  ///
  /// In en, this message translates to:
  /// **'Search by name or username'**
  String get searchMembers;

  /// No description provided for @noMembersMatch.
  ///
  /// In en, this message translates to:
  /// **'No one matches “{query}”'**
  String noMembersMatch(String query);

  /// No description provided for @membersTotal.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 member} other{{count} members}}'**
  String membersTotal(int count);

  /// No description provided for @viewAll.
  ///
  /// In en, this message translates to:
  /// **'View all'**
  String get viewAll;

  /// No description provided for @noAnnouncementsHere.
  ///
  /// In en, this message translates to:
  /// **'No announcements yet. Updates from your managers will show here.'**
  String get noAnnouncementsHere;

  /// No description provided for @noAnnouncementsHereStaff.
  ///
  /// In en, this message translates to:
  /// **'Nothing posted yet. Post the first update for your team.'**
  String get noAnnouncementsHereStaff;

  /// No description provided for @postedBy.
  ///
  /// In en, this message translates to:
  /// **'{name} · {time}'**
  String postedBy(String name, String time);

  /// No description provided for @andMoreStudents.
  ///
  /// In en, this message translates to:
  /// **'+{count}'**
  String andMoreStudents(int count);

  /// No description provided for @noStudentsYet.
  ///
  /// In en, this message translates to:
  /// **'No members yet. Share the invite code to bring them in.'**
  String get noStudentsYet;

  /// No description provided for @openWorkspace.
  ///
  /// In en, this message translates to:
  /// **'Open'**
  String get openWorkspace;

  /// No description provided for @openWorkspaceNamed.
  ///
  /// In en, this message translates to:
  /// **'Open {name}'**
  String openWorkspaceNamed(String name);

  /// No description provided for @teachingRole.
  ///
  /// In en, this message translates to:
  /// **'Managing'**
  String get teachingRole;

  /// No description provided for @searchWorkspaces.
  ///
  /// In en, this message translates to:
  /// **'Search workspaces'**
  String get searchWorkspaces;

  /// No description provided for @latestPrefix.
  ///
  /// In en, this message translates to:
  /// **'Latest: {title}'**
  String latestPrefix(String title);

  /// No description provided for @noWorkspaceMatches.
  ///
  /// In en, this message translates to:
  /// **'No workspace matches “{query}”'**
  String noWorkspaceMatches(String query);

  /// No description provided for @peopleFromWorkspaces.
  ///
  /// In en, this message translates to:
  /// **'People from your workspaces'**
  String get peopleFromWorkspaces;

  /// No description provided for @searchResultsTitle.
  ///
  /// In en, this message translates to:
  /// **'Results'**
  String get searchResultsTitle;

  /// No description provided for @newGroupRowSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Pick two or more people'**
  String get newGroupRowSubtitle;

  /// No description provided for @groupNameLabel.
  ///
  /// In en, this message translates to:
  /// **'Group name'**
  String get groupNameLabel;

  /// No description provided for @addDescription.
  ///
  /// In en, this message translates to:
  /// **'Add a description'**
  String get addDescription;

  /// No description provided for @pickAtLeastTwo.
  ///
  /// In en, this message translates to:
  /// **'Pick at least 2 people'**
  String get pickAtLeastTwo;

  /// No description provided for @createGroupCount.
  ///
  /// In en, this message translates to:
  /// **'Create group · {count}'**
  String createGroupCount(int count);

  /// No description provided for @showMoreCount.
  ///
  /// In en, this message translates to:
  /// **'Show more ({count})'**
  String showMoreCount(int count);

  /// No description provided for @selectExactlyOneMember.
  ///
  /// In en, this message translates to:
  /// **'Select exactly one person for a direct chat.'**
  String get selectExactlyOneMember;

  /// No description provided for @selectAtLeastTwoMembers.
  ///
  /// In en, this message translates to:
  /// **'Select at least two people for a group.'**
  String get selectAtLeastTwoMembers;

  /// No description provided for @removeFromSelection.
  ///
  /// In en, this message translates to:
  /// **'Remove {name}'**
  String removeFromSelection(String name);

  /// No description provided for @groupCreated.
  ///
  /// In en, this message translates to:
  /// **'Group “{name}” created'**
  String groupCreated(String name);

  /// No description provided for @noPeopleYet.
  ///
  /// In en, this message translates to:
  /// **'Search by name to find someone, or join a workspace to see your teammates here.'**
  String get noPeopleYet;

  /// No description provided for @addPeopleTitle.
  ///
  /// In en, this message translates to:
  /// **'Add people'**
  String get addPeopleTitle;

  /// No description provided for @addPeopleCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{Add 1 person} other{Add {count} people}}'**
  String addPeopleCount(int count);

  /// No description provided for @alreadyInGroup.
  ///
  /// In en, this message translates to:
  /// **'Already in the group'**
  String get alreadyInGroup;

  /// No description provided for @peopleAdded.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 person added} other{{count} people added}}'**
  String peopleAdded(int count);

  /// No description provided for @personAdded.
  ///
  /// In en, this message translates to:
  /// **'{name} added'**
  String personAdded(String name);

  /// No description provided for @serverDidNotAdd.
  ///
  /// In en, this message translates to:
  /// **'The server did not add {name}.'**
  String serverDidNotAdd(String name);

  /// No description provided for @peopleInChats.
  ///
  /// In en, this message translates to:
  /// **'People'**
  String get peopleInChats;

  /// No description provided for @messageAction.
  ///
  /// In en, this message translates to:
  /// **'Message'**
  String get messageAction;

  /// No description provided for @editGroup.
  ///
  /// In en, this message translates to:
  /// **'Edit group'**
  String get editGroup;

  /// No description provided for @mediaAndFiles.
  ///
  /// In en, this message translates to:
  /// **'Media & files'**
  String get mediaAndFiles;

  /// No description provided for @groupMembersCount.
  ///
  /// In en, this message translates to:
  /// **'Group · {count, plural, =1{1 member} other{{count} members}}'**
  String groupMembersCount(int count);

  /// No description provided for @searchInMembers.
  ///
  /// In en, this message translates to:
  /// **'Search members'**
  String get searchInMembers;

  /// No description provided for @noDescriptionYet.
  ///
  /// In en, this message translates to:
  /// **'No description'**
  String get noDescriptionYet;

  /// No description provided for @noUsersFoundFor.
  ///
  /// In en, this message translates to:
  /// **'No users found for \"{query}\".\nThey may not have an account yet, or may hide themselves from search.'**
  String noUsersFoundFor(String query);

  /// No description provided for @tapPeopleToAdd.
  ///
  /// In en, this message translates to:
  /// **'Tap people to add them. Search finds anyone by username or email.'**
  String get tapPeopleToAdd;

  /// No description provided for @roleChangedTo.
  ///
  /// In en, this message translates to:
  /// **'{name} is now {role}'**
  String roleChangedTo(String name, String role);

  /// No description provided for @groupUpdated.
  ///
  /// In en, this message translates to:
  /// **'Group updated'**
  String get groupUpdated;

  /// No description provided for @memberActionsFor.
  ///
  /// In en, this message translates to:
  /// **'Actions for {name}'**
  String memberActionsFor(String name);

  /// No description provided for @selectAConversation.
  ///
  /// In en, this message translates to:
  /// **'Pick a conversation'**
  String get selectAConversation;

  /// No description provided for @selectAConversationBody.
  ///
  /// In en, this message translates to:
  /// **'Choose a chat on the left, or start a new one.'**
  String get selectAConversationBody;

  /// Chat preview of a photo message
  ///
  /// In en, this message translates to:
  /// **'Photo'**
  String get previewPhoto;

  /// Chat preview of a voice message
  ///
  /// In en, this message translates to:
  /// **'Voice message'**
  String get previewVoiceMessage;

  /// No description provided for @typingIndicator.
  ///
  /// In en, this message translates to:
  /// **'typing…'**
  String get typingIndicator;

  /// No description provided for @userIsTyping.
  ///
  /// In en, this message translates to:
  /// **'{name} is typing…'**
  String userIsTyping(String name);

  /// No description provided for @peopleAreTyping.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 person is typing…} other{{count} people are typing…}}'**
  String peopleAreTyping(int count);

  /// No description provided for @forwardAction.
  ///
  /// In en, this message translates to:
  /// **'Forward'**
  String get forwardAction;

  /// No description provided for @forwardedLabel.
  ///
  /// In en, this message translates to:
  /// **'Forwarded'**
  String get forwardedLabel;

  /// No description provided for @forwardToTitle.
  ///
  /// In en, this message translates to:
  /// **'Forward to…'**
  String get forwardToTitle;

  /// No description provided for @forwardSearchChats.
  ///
  /// In en, this message translates to:
  /// **'Search chats'**
  String get forwardSearchChats;

  /// No description provided for @forwardNoChats.
  ///
  /// In en, this message translates to:
  /// **'No chats to forward to yet.'**
  String get forwardNoChats;

  /// No description provided for @forwardNoMatches.
  ///
  /// In en, this message translates to:
  /// **'No chats match your search.'**
  String get forwardNoMatches;

  /// No description provided for @forwardSelectedCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 chat selected} other{{count} chats selected}}'**
  String forwardSelectedCount(int count);

  /// No description provided for @forwardLimitReached.
  ///
  /// In en, this message translates to:
  /// **'You can forward to up to {max} chats at once.'**
  String forwardLimitReached(int max);

  /// No description provided for @forwardedToChats.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{Forwarded} other{Forwarded to {count} chats}}'**
  String forwardedToChats(int count);

  /// No description provided for @forwardSomeFailed.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 message couldn’t be forwarded.} other{{count} messages couldn’t be forwarded.}}'**
  String forwardSomeFailed(int count);

  /// No description provided for @forwardUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Only sent messages can be forwarded.'**
  String get forwardUnavailable;

  /// No description provided for @reactAction.
  ///
  /// In en, this message translates to:
  /// **'React'**
  String get reactAction;

  /// No description provided for @moreReactions.
  ///
  /// In en, this message translates to:
  /// **'More emojis'**
  String get moreReactions;

  /// No description provided for @reactionsTitle.
  ///
  /// In en, this message translates to:
  /// **'Reactions'**
  String get reactionsTitle;

  /// No description provided for @reactionTapToRemove.
  ///
  /// In en, this message translates to:
  /// **'Tap to remove'**
  String get reactionTapToRemove;

  /// No description provided for @editingMessage.
  ///
  /// In en, this message translates to:
  /// **'Editing message'**
  String get editingMessage;

  /// No description provided for @cancelEdit.
  ///
  /// In en, this message translates to:
  /// **'Cancel editing'**
  String get cancelEdit;

  /// No description provided for @saveEdit.
  ///
  /// In en, this message translates to:
  /// **'Save changes'**
  String get saveEdit;

  /// No description provided for @editedLabel.
  ///
  /// In en, this message translates to:
  /// **'Edited'**
  String get editedLabel;

  /// No description provided for @editFailed.
  ///
  /// In en, this message translates to:
  /// **'Your edit couldn’t be saved.'**
  String get editFailed;

  /// No description provided for @editOffline.
  ///
  /// In en, this message translates to:
  /// **'You’re offline. Try editing again when you’re connected.'**
  String get editOffline;

  /// No description provided for @messageTooLong.
  ///
  /// In en, this message translates to:
  /// **'This message is too long. Shorten it or send it in parts.'**
  String get messageTooLong;

  /// No description provided for @reactionFailed.
  ///
  /// In en, this message translates to:
  /// **'Your reaction couldn’t be saved.'**
  String get reactionFailed;

  /// No description provided for @reactionOffline.
  ///
  /// In en, this message translates to:
  /// **'You’re offline. Try reacting again when you’re connected.'**
  String get reactionOffline;

  /// No description provided for @reactionChipLabel.
  ///
  /// In en, this message translates to:
  /// **'{emoji} {count, plural, =1{1 reaction} other{{count} reactions}}'**
  String reactionChipLabel(String emoji, int count);

  /// No description provided for @reactedWith.
  ///
  /// In en, this message translates to:
  /// **'Reacted with {emoji}'**
  String reactedWith(String emoji);

  /// No description provided for @forwardRecentChats.
  ///
  /// In en, this message translates to:
  /// **'Recent chats'**
  String get forwardRecentChats;

  /// No description provided for @forwardingMessages.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{Forwarding 1 message} other{Forwarding {count} messages}}'**
  String forwardingMessages(int count);

  /// No description provided for @reactionsCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 reaction} other{{count} reactions}}'**
  String reactionsCount(int count);

  /// No description provided for @reactionsAll.
  ///
  /// In en, this message translates to:
  /// **'All'**
  String get reactionsAll;

  /// Group picker: ticks every person in the list
  ///
  /// In en, this message translates to:
  /// **'Select all ({count})'**
  String selectAllCount(int count);

  /// Group picker: unticks every person in the list
  ///
  /// In en, this message translates to:
  /// **'Deselect all'**
  String get deselectAll;

  /// Profile switch: sender and excerpt in closed-app chat pushes
  ///
  /// In en, this message translates to:
  /// **'Show message previews'**
  String get showMessagePreviews;

  /// No description provided for @showMessagePreviewsHelp.
  ///
  /// In en, this message translates to:
  /// **'Show the sender and a short message excerpt in push notifications on this device. These may appear on your lock screen.'**
  String get showMessagePreviewsHelp;

  /// No description provided for @messagePreviewsSaveFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t save this setting. Your previous choice is still on.'**
  String get messagePreviewsSaveFailed;

  /// No description provided for @play.
  ///
  /// In en, this message translates to:
  /// **'Play'**
  String get play;

  /// No description provided for @pause.
  ///
  /// In en, this message translates to:
  /// **'Pause'**
  String get pause;

  /// No description provided for @savedToGallery.
  ///
  /// In en, this message translates to:
  /// **'Saved to your gallery'**
  String get savedToGallery;

  /// No description provided for @savedToDownloads.
  ///
  /// In en, this message translates to:
  /// **'Saved to Downloads'**
  String get savedToDownloads;

  /// No description provided for @allowPhotosToSave.
  ///
  /// In en, this message translates to:
  /// **'Allow photo access in Settings to save'**
  String get allowPhotosToSave;

  /// No description provided for @couldNotSaveMedia.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t save it. Try again.'**
  String get couldNotSaveMedia;

  /// No description provided for @saveToPhone.
  ///
  /// In en, this message translates to:
  /// **'Save'**
  String get saveToPhone;

  /// No description provided for @openWith.
  ///
  /// In en, this message translates to:
  /// **'Open with…'**
  String get openWith;

  /// No description provided for @mediaPosition.
  ///
  /// In en, this message translates to:
  /// **'{current} of {total}'**
  String mediaPosition(int current, int total);

  /// No description provided for @addText.
  ///
  /// In en, this message translates to:
  /// **'Add text'**
  String get addText;

  /// No description provided for @editText.
  ///
  /// In en, this message translates to:
  /// **'Edit text'**
  String get editText;

  /// No description provided for @typeSomething.
  ///
  /// In en, this message translates to:
  /// **'Type something'**
  String get typeSomething;

  /// No description provided for @undo.
  ///
  /// In en, this message translates to:
  /// **'Undo'**
  String get undo;

  /// No description provided for @cropAndRotate.
  ///
  /// In en, this message translates to:
  /// **'Crop and rotate'**
  String get cropAndRotate;

  /// No description provided for @draw.
  ///
  /// In en, this message translates to:
  /// **'Draw'**
  String get draw;

  /// No description provided for @cropFree.
  ///
  /// In en, this message translates to:
  /// **'Free'**
  String get cropFree;

  /// No description provided for @cropSquare.
  ///
  /// In en, this message translates to:
  /// **'Square'**
  String get cropSquare;

  /// No description provided for @rotate.
  ///
  /// In en, this message translates to:
  /// **'Rotate'**
  String get rotate;

  /// No description provided for @penSize.
  ///
  /// In en, this message translates to:
  /// **'Pen size'**
  String get penSize;

  /// No description provided for @editPhotoHint.
  ///
  /// In en, this message translates to:
  /// **'Crop, draw or add text, then send'**
  String get editPhotoHint;

  /// No description provided for @couldNotSaveEdits.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t apply the edits. Try again.'**
  String get couldNotSaveEdits;

  /// No description provided for @shareMedia.
  ///
  /// In en, this message translates to:
  /// **'Share'**
  String get shareMedia;

  /// No description provided for @forwardMedia.
  ///
  /// In en, this message translates to:
  /// **'Forward'**
  String get forwardMedia;

  /// No description provided for @editAndSendPhoto.
  ///
  /// In en, this message translates to:
  /// **'Edit and send'**
  String get editAndSendPhoto;

  /// No description provided for @moreMediaOptions.
  ///
  /// In en, this message translates to:
  /// **'More'**
  String get moreMediaOptions;

  /// No description provided for @messageInfo.
  ///
  /// In en, this message translates to:
  /// **'Message info'**
  String get messageInfo;

  /// No description provided for @messageInfoReadBy.
  ///
  /// In en, this message translates to:
  /// **'Read by'**
  String get messageInfoReadBy;

  /// No description provided for @messageInfoDeliveredTo.
  ///
  /// In en, this message translates to:
  /// **'Delivered to'**
  String get messageInfoDeliveredTo;

  /// No description provided for @messageInfoRemaining.
  ///
  /// In en, this message translates to:
  /// **'Remaining {count}'**
  String messageInfoRemaining(int count);

  /// No description provided for @messageInfoRead.
  ///
  /// In en, this message translates to:
  /// **'Read'**
  String get messageInfoRead;

  /// No description provided for @messageInfoDelivered.
  ///
  /// In en, this message translates to:
  /// **'Delivered'**
  String get messageInfoDelivered;

  /// No description provided for @messageInfoYesterday.
  ///
  /// In en, this message translates to:
  /// **'Yesterday'**
  String get messageInfoYesterday;

  /// No description provided for @messageInfoEveryoneRead.
  ///
  /// In en, this message translates to:
  /// **'Everyone has read it'**
  String get messageInfoEveryoneRead;

  /// No description provided for @messageInfoReceiptsOff.
  ///
  /// In en, this message translates to:
  /// **'Your read receipts are off, so you can\'t see who read your messages.'**
  String get messageInfoReceiptsOff;

  /// No description provided for @messageInfoWaiting.
  ///
  /// In en, this message translates to:
  /// **'Not yet'**
  String get messageInfoWaiting;

  /// No description provided for @unreadMessagesDivider.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 unread message} other{{count} unread messages}}'**
  String unreadMessagesDivider(int count);

  /// No description provided for @couldNotShareMedia.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t open sharing. Try again.'**
  String get couldNotShareMedia;

  /// No description provided for @submittedAndReviewed.
  ///
  /// In en, this message translates to:
  /// **'Submitted — reviewed, score {score}.'**
  String submittedAndReviewed(String score);

  /// No description provided for @scoreValue.
  ///
  /// In en, this message translates to:
  /// **'Score: {score}'**
  String scoreValue(String score);

  /// No description provided for @reviewedWithScore.
  ///
  /// In en, this message translates to:
  /// **'Reviewed — {score}'**
  String reviewedWithScore(String score);

  /// No description provided for @reviewPerson.
  ///
  /// In en, this message translates to:
  /// **'Review {name}'**
  String reviewPerson(String name);

  /// No description provided for @reviewedOn.
  ///
  /// In en, this message translates to:
  /// **'Reviewed {date}'**
  String reviewedOn(String date);

  /// No description provided for @enterAValidScoreFrom.
  ///
  /// In en, this message translates to:
  /// **'Enter a valid score from 0 to {max}.'**
  String enterAValidScoreFrom(String max);

  /// No description provided for @sentBackUpdateBelow.
  ///
  /// In en, this message translates to:
  /// **'Sent back for changes. Update your work below.'**
  String get sentBackUpdateBelow;

  /// No description provided for @searchWorkspacesHint.
  ///
  /// In en, this message translates to:
  /// **'Search by workspace name or manager'**
  String get searchWorkspacesHint;

  /// No description provided for @chooseNewPhoto.
  ///
  /// In en, this message translates to:
  /// **'Choose a new photo'**
  String get chooseNewPhoto;

  /// No description provided for @removePhoto.
  ///
  /// In en, this message translates to:
  /// **'Remove photo'**
  String get removePhoto;

  /// No description provided for @removeProfilePhotoQuestion.
  ///
  /// In en, this message translates to:
  /// **'Remove your profile photo?'**
  String get removeProfilePhotoQuestion;

  /// No description provided for @removeProfilePhotoMessage.
  ///
  /// In en, this message translates to:
  /// **'People will see your initials instead. You can add a photo again at any time.'**
  String get removeProfilePhotoMessage;

  /// No description provided for @profilePhotoRemoved.
  ///
  /// In en, this message translates to:
  /// **'Profile photo removed.'**
  String get profilePhotoRemoved;

  /// No description provided for @couldNotRemoveThePhoto.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t remove the photo. Check your connection and try again.'**
  String get couldNotRemoveThePhoto;

  /// No description provided for @tapThePhotoToChangeOrRemoveIt.
  ///
  /// In en, this message translates to:
  /// **'Tap the photo to change or remove it'**
  String get tapThePhotoToChangeOrRemoveIt;

  /// No description provided for @subTabNotYet.
  ///
  /// In en, this message translates to:
  /// **'Not yet'**
  String get subTabNotYet;

  /// No description provided for @subTabNotYetChip.
  ///
  /// In en, this message translates to:
  /// **'Not handed in yet'**
  String get subTabNotYetChip;

  /// No description provided for @subNotYetHint.
  ///
  /// In en, this message translates to:
  /// **'The deadline hasn\'t passed: these members can still hand in. They count as missing only after it.'**
  String get subNotYetHint;

  /// No description provided for @addMemberSearchLabel.
  ///
  /// In en, this message translates to:
  /// **'Name, username or email'**
  String get addMemberSearchLabel;

  /// No description provided for @addMemberSearchHint.
  ///
  /// In en, this message translates to:
  /// **'e.g. Sara, @sara or sara@company.com'**
  String get addMemberSearchHint;

  /// No description provided for @addMemberQueryTooShort.
  ///
  /// In en, this message translates to:
  /// **'Type at least 2 characters.'**
  String get addMemberQueryTooShort;

  /// No description provided for @noUserMatches.
  ///
  /// In en, this message translates to:
  /// **'No one found for “{query}”. Check the spelling; people who turned off being found by username don\'t appear.'**
  String noUserMatches(String query);

  /// No description provided for @everyoneFoundIsMember.
  ///
  /// In en, this message translates to:
  /// **'Everyone found for “{query}” is already in this workspace.'**
  String everyoneFoundIsMember(String query);

  /// No description provided for @candidatesMatch.
  ///
  /// In en, this message translates to:
  /// **'{count} people match “{query}”. Pick who to add:'**
  String candidatesMatch(int count, String query);

  /// No description provided for @searchingPeople.
  ///
  /// In en, this message translates to:
  /// **'Searching…'**
  String get searchingPeople;

  /// No description provided for @addMemberPickHint.
  ///
  /// In en, this message translates to:
  /// **'Tap a person to choose them, then Add.'**
  String get addMemberPickHint;

  /// No description provided for @keptFirstN.
  ///
  /// In en, this message translates to:
  /// **'Up to {max} at a time: the first {max} were kept.'**
  String keptFirstN(int max);

  /// No description provided for @editThisPhoto.
  ///
  /// In en, this message translates to:
  /// **'Edit photo'**
  String get editThisPhoto;

  /// No description provided for @reviewCountOf.
  ///
  /// In en, this message translates to:
  /// **'{index} of {count}'**
  String reviewCountOf(int index, int count);

  /// No description provided for @sendNCount.
  ///
  /// In en, this message translates to:
  /// **'Send {count}'**
  String sendNCount(int count);

  /// No description provided for @videoCannotBeEdited.
  ///
  /// In en, this message translates to:
  /// **'Videos are sent as they are.'**
  String get videoCannotBeEdited;

  /// No description provided for @addACaption.
  ///
  /// In en, this message translates to:
  /// **'Add a caption…'**
  String get addACaption;

  /// No description provided for @cropOriginal.
  ///
  /// In en, this message translates to:
  /// **'Original'**
  String get cropOriginal;

  /// No description provided for @slideToCancel.
  ///
  /// In en, this message translates to:
  /// **'Slide to cancel'**
  String get slideToCancel;

  /// No description provided for @holdToRecord.
  ///
  /// In en, this message translates to:
  /// **'Hold to record, release to send'**
  String get holdToRecord;

  /// No description provided for @slideUpToLock.
  ///
  /// In en, this message translates to:
  /// **'Slide up to lock'**
  String get slideUpToLock;

  /// No description provided for @albumPhotos.
  ///
  /// In en, this message translates to:
  /// **'{count} photos'**
  String albumPhotos(int count);

  /// No description provided for @twoAreTyping.
  ///
  /// In en, this message translates to:
  /// **'{first} and {second} are typing…'**
  String twoAreTyping(String first, String second);

  /// No description provided for @manyAreTyping.
  ///
  /// In en, this message translates to:
  /// **'{first}, {second} and {others} more are typing…'**
  String manyAreTyping(String first, String second, int others);

  /// No description provided for @someoneIsTyping.
  ///
  /// In en, this message translates to:
  /// **'Someone is typing'**
  String get someoneIsTyping;

  /// No description provided for @noLongerInWorkspace.
  ///
  /// In en, this message translates to:
  /// **'You’re no longer in this workspace.'**
  String get noLongerInWorkspace;

  /// No description provided for @someDeadlinesDidNotLoad.
  ///
  /// In en, this message translates to:
  /// **'Some workspaces’ tasks couldn’t load, so this list may be incomplete. Pull down to try again.'**
  String get someDeadlinesDidNotLoad;

  /// No description provided for @untitledTask.
  ///
  /// In en, this message translates to:
  /// **'Untitled task'**
  String get untitledTask;

  /// No description provided for @announcementFallback.
  ///
  /// In en, this message translates to:
  /// **'Announcement'**
  String get announcementFallback;

  /// No description provided for @couldNotLoadWorkspaces.
  ///
  /// In en, this message translates to:
  /// **'Could not load workspaces.'**
  String get couldNotLoadWorkspaces;

  /// No description provided for @couldNotLoadHome.
  ///
  /// In en, this message translates to:
  /// **'Could not load Home.'**
  String get couldNotLoadHome;

  /// No description provided for @coverImageTypes.
  ///
  /// In en, this message translates to:
  /// **'Choose a JPEG, PNG, GIF or WebP image.'**
  String get coverImageTypes;

  /// No description provided for @coverImageTooLarge.
  ///
  /// In en, this message translates to:
  /// **'Cover images must be 50 MB or smaller.'**
  String get coverImageTooLarge;

  /// No description provided for @offlineSavedWhen.
  ///
  /// In en, this message translates to:
  /// **'Offline · showing what was saved {when}'**
  String offlineSavedWhen(String when);

  /// No description provided for @mediaAutoDownload.
  ///
  /// In en, this message translates to:
  /// **'Media auto-download'**
  String get mediaAutoDownload;

  /// No description provided for @mediaAutoDownloadSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Photos, audio, videos and files'**
  String get mediaAutoDownloadSubtitle;

  /// No description provided for @whenUsingMobileData.
  ///
  /// In en, this message translates to:
  /// **'When using mobile data'**
  String get whenUsingMobileData;

  /// No description provided for @whenOnWifi.
  ///
  /// In en, this message translates to:
  /// **'When connected on Wi-Fi'**
  String get whenOnWifi;

  /// No description provided for @autoDownloadPhotos.
  ///
  /// In en, this message translates to:
  /// **'Photos'**
  String get autoDownloadPhotos;

  /// No description provided for @autoDownloadAudio.
  ///
  /// In en, this message translates to:
  /// **'Audio'**
  String get autoDownloadAudio;

  /// No description provided for @autoDownloadVideos.
  ///
  /// In en, this message translates to:
  /// **'Videos'**
  String get autoDownloadVideos;

  /// No description provided for @autoDownloadDocuments.
  ///
  /// In en, this message translates to:
  /// **'Documents'**
  String get autoDownloadDocuments;

  /// No description provided for @voiceMessagesAlwaysDownload.
  ///
  /// In en, this message translates to:
  /// **'Voice messages are always downloaded so they play right away. Anything else waits for a tap.'**
  String get voiceMessagesAlwaysDownload;

  /// No description provided for @tapToDownloadSize.
  ///
  /// In en, this message translates to:
  /// **'Tap to download · {size}'**
  String tapToDownloadSize(String size);

  /// No description provided for @tapToDownload.
  ///
  /// In en, this message translates to:
  /// **'Tap to download'**
  String get tapToDownload;

  /// No description provided for @tomorrowAt.
  ///
  /// In en, this message translates to:
  /// **'Tomorrow · {time}'**
  String tomorrowAt(String time);

  /// No description provided for @yesterdayAt.
  ///
  /// In en, this message translates to:
  /// **'Yesterday · {time}'**
  String yesterdayAt(String time);

  /// No description provided for @taskGroupOverdue.
  ///
  /// In en, this message translates to:
  /// **'Overdue'**
  String get taskGroupOverdue;

  /// No description provided for @taskGroupNext7Days.
  ///
  /// In en, this message translates to:
  /// **'Next 7 days'**
  String get taskGroupNext7Days;

  /// No description provided for @taskGroupLater.
  ///
  /// In en, this message translates to:
  /// **'Later'**
  String get taskGroupLater;

  /// No description provided for @taskGroupNoDueDate.
  ///
  /// In en, this message translates to:
  /// **'No due date'**
  String get taskGroupNoDueDate;

  /// No description provided for @taskGroupDone.
  ///
  /// In en, this message translates to:
  /// **'Done'**
  String get taskGroupDone;

  /// No description provided for @submittedWhen.
  ///
  /// In en, this message translates to:
  /// **'Submitted {time}'**
  String submittedWhen(String time);

  /// No description provided for @downloadNamed.
  ///
  /// In en, this message translates to:
  /// **'Download {name}'**
  String downloadNamed(String name);

  /// No description provided for @newFileSize.
  ///
  /// In en, this message translates to:
  /// **'New · {size}'**
  String newFileSize(String size);

  /// No description provided for @readReceiptsBody.
  ///
  /// In en, this message translates to:
  /// **'Let others see when you\'ve read their messages.'**
  String get readReceiptsBody;

  /// No description provided for @chatThemeMaroon.
  ///
  /// In en, this message translates to:
  /// **'Maroon'**
  String get chatThemeMaroon;

  /// No description provided for @chatThemeBerry.
  ///
  /// In en, this message translates to:
  /// **'Berry'**
  String get chatThemeBerry;

  /// No description provided for @chatThemeOcean.
  ///
  /// In en, this message translates to:
  /// **'Ocean'**
  String get chatThemeOcean;

  /// No description provided for @chatThemeSunset.
  ///
  /// In en, this message translates to:
  /// **'Sunset'**
  String get chatThemeSunset;

  /// No description provided for @chatThemeMint.
  ///
  /// In en, this message translates to:
  /// **'Mint'**
  String get chatThemeMint;

  /// No description provided for @chatThemeGrape.
  ///
  /// In en, this message translates to:
  /// **'Grape'**
  String get chatThemeGrape;

  /// No description provided for @chatThemeLagoon.
  ///
  /// In en, this message translates to:
  /// **'Lagoon'**
  String get chatThemeLagoon;

  /// No description provided for @chatThemeHoney.
  ///
  /// In en, this message translates to:
  /// **'Honey'**
  String get chatThemeHoney;

  /// No description provided for @chatThemeSlate.
  ///
  /// In en, this message translates to:
  /// **'Slate'**
  String get chatThemeSlate;

  /// No description provided for @chatThemeMagenta.
  ///
  /// In en, this message translates to:
  /// **'Magenta'**
  String get chatThemeMagenta;

  /// No description provided for @chatBubbleColorIs.
  ///
  /// In en, this message translates to:
  /// **'Chat bubble color, {name}'**
  String chatBubbleColorIs(String name);

  /// No description provided for @chatThemeOption.
  ///
  /// In en, this message translates to:
  /// **'{name} theme'**
  String chatThemeOption(String name);

  /// No description provided for @captionColorNumber.
  ///
  /// In en, this message translates to:
  /// **'Caption color {number}'**
  String captionColorNumber(int number);

  /// No description provided for @verificationDigitLabel.
  ///
  /// In en, this message translates to:
  /// **'Verification code digit {index} of {count}'**
  String verificationDigitLabel(int index, int count);

  /// No description provided for @notShared.
  ///
  /// In en, this message translates to:
  /// **'Not shared'**
  String get notShared;

  /// No description provided for @noWorkspacesFoundFor.
  ///
  /// In en, this message translates to:
  /// **'No workspaces found for \"{query}\"'**
  String noWorkspacesFoundFor(String query);

  /// No description provided for @messageInstructor.
  ///
  /// In en, this message translates to:
  /// **'Message the instructor'**
  String get messageInstructor;

  /// No description provided for @lockedNextStep.
  ///
  /// In en, this message translates to:
  /// **'Need more time? Ask the instructor; they can reopen it or allow a late submission.'**
  String get lockedNextStep;

  /// No description provided for @instructor.
  ///
  /// In en, this message translates to:
  /// **'Instructor'**
  String get instructor;

  /// No description provided for @dueOnPassed.
  ///
  /// In en, this message translates to:
  /// **'Due {date} (passed)'**
  String dueOnPassed(String date);

  /// No description provided for @taskPublishedWhen.
  ///
  /// In en, this message translates to:
  /// **'Task published {date}'**
  String taskPublishedWhen(String date);

  /// No description provided for @seeWhoHasntSubmitted.
  ///
  /// In en, this message translates to:
  /// **'See who hasn’t submitted'**
  String get seeWhoHasntSubmitted;

  /// No description provided for @youCanResubmitBeforeDeadline.
  ///
  /// In en, this message translates to:
  /// **'You can resubmit or update your work before the deadline.'**
  String get youCanResubmitBeforeDeadline;

  /// No description provided for @uploadingEllipsis.
  ///
  /// In en, this message translates to:
  /// **'Uploading…'**
  String get uploadingEllipsis;

  /// No description provided for @submissionsCount.
  ///
  /// In en, this message translates to:
  /// **'Submissions ({count})'**
  String submissionsCount(int count);

  /// No description provided for @couldNotReadNamed.
  ///
  /// In en, this message translates to:
  /// **'Could not read {name}.'**
  String couldNotReadNamed(String name);

  /// No description provided for @roleOwner.
  ///
  /// In en, this message translates to:
  /// **'Owner'**
  String get roleOwner;

  /// No description provided for @starterHi.
  ///
  /// In en, this message translates to:
  /// **'👋 Hi!'**
  String get starterHi;

  /// No description provided for @starterNotes.
  ///
  /// In en, this message translates to:
  /// **'Can you share the notes?'**
  String get starterNotes;

  /// No description provided for @starterDeadline.
  ///
  /// In en, this message translates to:
  /// **'When is the deadline?'**
  String get starterDeadline;

  /// No description provided for @starterDone.
  ///
  /// In en, this message translates to:
  /// **'Done ✓'**
  String get starterDone;

  /// No description provided for @chatFileEmpty.
  ///
  /// In en, this message translates to:
  /// **'The file is empty.'**
  String get chatFileEmpty;

  /// No description provided for @chatFileOverLimit.
  ///
  /// In en, this message translates to:
  /// **'Files larger than 1 GB can’t be sent.'**
  String get chatFileOverLimit;

  /// No description provided for @chatFileTypeNotSupported.
  ///
  /// In en, this message translates to:
  /// **'This type of file is not supported in chat.'**
  String get chatFileTypeNotSupported;

  /// No description provided for @chatAttachmentNotSentYet.
  ///
  /// In en, this message translates to:
  /// **'This attachment hasn’t been sent yet.'**
  String get chatAttachmentNotSentYet;

  /// No description provided for @chatCouldNotAddMembers.
  ///
  /// In en, this message translates to:
  /// **'Could not add members.'**
  String get chatCouldNotAddMembers;

  /// No description provided for @chatDeleting.
  ///
  /// In en, this message translates to:
  /// **'Deleting…'**
  String get chatDeleting;

  /// No description provided for @chatDraftLabel.
  ///
  /// In en, this message translates to:
  /// **'Draft:'**
  String get chatDraftLabel;

  /// No description provided for @chatConnecting.
  ///
  /// In en, this message translates to:
  /// **'Connecting…'**
  String get chatConnecting;

  /// No description provided for @chatWaitingForNetwork.
  ///
  /// In en, this message translates to:
  /// **'Waiting for network…'**
  String get chatWaitingForNetwork;

  /// No description provided for @swipePin.
  ///
  /// In en, this message translates to:
  /// **'Pin'**
  String get swipePin;

  /// No description provided for @swipeUnpin.
  ///
  /// In en, this message translates to:
  /// **'Unpin'**
  String get swipeUnpin;

  /// No description provided for @swipeRead.
  ///
  /// In en, this message translates to:
  /// **'Read'**
  String get swipeRead;

  /// No description provided for @swipeUnread.
  ///
  /// In en, this message translates to:
  /// **'Unread'**
  String get swipeUnread;

  /// No description provided for @chatPin.
  ///
  /// In en, this message translates to:
  /// **'Pin chat'**
  String get chatPin;

  /// No description provided for @chatUnpin.
  ///
  /// In en, this message translates to:
  /// **'Unpin chat'**
  String get chatUnpin;

  /// No description provided for @chatMarkRead.
  ///
  /// In en, this message translates to:
  /// **'Mark as read'**
  String get chatMarkRead;

  /// No description provided for @chatMarkUnread.
  ///
  /// In en, this message translates to:
  /// **'Mark as unread'**
  String get chatMarkUnread;

  /// No description provided for @chatMarkedUnread.
  ///
  /// In en, this message translates to:
  /// **'Marked as unread'**
  String get chatMarkedUnread;

  /// No description provided for @chatTextCopied.
  ///
  /// In en, this message translates to:
  /// **'Copied'**
  String get chatTextCopied;

  /// No description provided for @messageInfoBefore.
  ///
  /// In en, this message translates to:
  /// **'Before {time}'**
  String messageInfoBefore(String time);

  /// No description provided for @messageInfoTimeUnknown.
  ///
  /// In en, this message translates to:
  /// **'Time unavailable'**
  String get messageInfoTimeUnknown;

  /// No description provided for @messageInfoPeerMayHide.
  ///
  /// In en, this message translates to:
  /// **'If {name} has read receipts off, this stays \"Not yet\" even after they read it.'**
  String messageInfoPeerMayHide(String name);

  /// No description provided for @replyingToYou.
  ///
  /// In en, this message translates to:
  /// **'Replying to yourself'**
  String get replyingToYou;

  /// No description provided for @sentBy.
  ///
  /// In en, this message translates to:
  /// **'Sent by {name}'**
  String sentBy(String name);

  /// No description provided for @sentByYou.
  ///
  /// In en, this message translates to:
  /// **'Sent by you'**
  String get sentByYou;

  /// No description provided for @mediaTabMedia.
  ///
  /// In en, this message translates to:
  /// **'Media'**
  String get mediaTabMedia;

  /// No description provided for @mediaTabDocs.
  ///
  /// In en, this message translates to:
  /// **'Docs'**
  String get mediaTabDocs;

  /// No description provided for @mediaTabLinks.
  ///
  /// In en, this message translates to:
  /// **'Links'**
  String get mediaTabLinks;

  /// No description provided for @noMatchingMedia.
  ///
  /// In en, this message translates to:
  /// **'No matching media'**
  String get noMatchingMedia;

  /// No description provided for @noMediaSharedYet.
  ///
  /// In en, this message translates to:
  /// **'No media shared yet'**
  String get noMediaSharedYet;

  /// No description provided for @noMatchingStickers.
  ///
  /// In en, this message translates to:
  /// **'No matching stickers'**
  String get noMatchingStickers;

  /// No description provided for @noStickersSharedYet.
  ///
  /// In en, this message translates to:
  /// **'No stickers shared yet'**
  String get noStickersSharedYet;

  /// No description provided for @thisMonth.
  ///
  /// In en, this message translates to:
  /// **'This month'**
  String get thisMonth;

  /// No description provided for @memberRemoved.
  ///
  /// In en, this message translates to:
  /// **'{name} removed.'**
  String memberRemoved(String name);

  /// No description provided for @infoSearch.
  ///
  /// In en, this message translates to:
  /// **'Search'**
  String get infoSearch;

  /// No description provided for @infoPin.
  ///
  /// In en, this message translates to:
  /// **'Pin'**
  String get infoPin;

  /// No description provided for @infoUnpin.
  ///
  /// In en, this message translates to:
  /// **'Unpin'**
  String get infoUnpin;

  /// No description provided for @showKeyboard.
  ///
  /// In en, this message translates to:
  /// **'Keyboard'**
  String get showKeyboard;

  /// No description provided for @stickersAndEmoji.
  ///
  /// In en, this message translates to:
  /// **'Stickers and emoji'**
  String get stickersAndEmoji;

  /// No description provided for @emojiTab.
  ///
  /// In en, this message translates to:
  /// **'Emoji'**
  String get emojiTab;

  /// No description provided for @emojiRecent.
  ///
  /// In en, this message translates to:
  /// **'Recently used'**
  String get emojiRecent;

  /// No description provided for @emojiSmileys.
  ///
  /// In en, this message translates to:
  /// **'Smileys'**
  String get emojiSmileys;

  /// No description provided for @emojiPeople.
  ///
  /// In en, this message translates to:
  /// **'People'**
  String get emojiPeople;

  /// No description provided for @emojiNature.
  ///
  /// In en, this message translates to:
  /// **'Nature'**
  String get emojiNature;

  /// No description provided for @emojiFood.
  ///
  /// In en, this message translates to:
  /// **'Food'**
  String get emojiFood;

  /// No description provided for @emojiActivities.
  ///
  /// In en, this message translates to:
  /// **'Activities'**
  String get emojiActivities;

  /// No description provided for @emojiTravel.
  ///
  /// In en, this message translates to:
  /// **'Travel'**
  String get emojiTravel;

  /// No description provided for @emojiObjects.
  ///
  /// In en, this message translates to:
  /// **'Objects'**
  String get emojiObjects;

  /// No description provided for @emojiSymbols.
  ///
  /// In en, this message translates to:
  /// **'Symbols'**
  String get emojiSymbols;

  /// No description provided for @emojiBackspace.
  ///
  /// In en, this message translates to:
  /// **'Delete the last character'**
  String get emojiBackspace;

  /// No description provided for @textFormatting.
  ///
  /// In en, this message translates to:
  /// **'Text formatting'**
  String get textFormatting;

  /// No description provided for @closeTextFormatting.
  ///
  /// In en, this message translates to:
  /// **'Close text formatting'**
  String get closeTextFormatting;

  /// No description provided for @formatBold.
  ///
  /// In en, this message translates to:
  /// **'Bold'**
  String get formatBold;

  /// No description provided for @formatItalic.
  ///
  /// In en, this message translates to:
  /// **'Italic'**
  String get formatItalic;

  /// No description provided for @formatUnderline.
  ///
  /// In en, this message translates to:
  /// **'Underline'**
  String get formatUnderline;

  /// No description provided for @formatStrikethrough.
  ///
  /// In en, this message translates to:
  /// **'Strikethrough'**
  String get formatStrikethrough;

  /// No description provided for @formatCode.
  ///
  /// In en, this message translates to:
  /// **'Code'**
  String get formatCode;

  /// No description provided for @formatCodeBlock.
  ///
  /// In en, this message translates to:
  /// **'Code block'**
  String get formatCodeBlock;

  /// No description provided for @formatBulletedList.
  ///
  /// In en, this message translates to:
  /// **'Bulleted list'**
  String get formatBulletedList;

  /// No description provided for @formatNumberedList.
  ///
  /// In en, this message translates to:
  /// **'Numbered list'**
  String get formatNumberedList;

  /// No description provided for @formatQuote.
  ///
  /// In en, this message translates to:
  /// **'Quote'**
  String get formatQuote;
}

class _AppLocalizationsDelegate
    extends LocalizationsDelegate<AppLocalizations> {
  const _AppLocalizationsDelegate();

  @override
  Future<AppLocalizations> load(Locale locale) {
    return SynchronousFuture<AppLocalizations>(lookupAppLocalizations(locale));
  }

  @override
  bool isSupported(Locale locale) =>
      <String>['ar', 'en'].contains(locale.languageCode);

  @override
  bool shouldReload(_AppLocalizationsDelegate old) => false;
}

AppLocalizations lookupAppLocalizations(Locale locale) {
  // Lookup logic when only language code is specified.
  switch (locale.languageCode) {
    case 'ar':
      return AppLocalizationsAr();
    case 'en':
      return AppLocalizationsEn();
  }

  throw FlutterError(
    'AppLocalizations.delegate failed to load unsupported locale "$locale". This is likely '
    'an issue with the localizations generation tool. Please file an issue '
    'on GitHub with a reproducible sample app and the gen-l10n configuration '
    'that was used.',
  );
}
