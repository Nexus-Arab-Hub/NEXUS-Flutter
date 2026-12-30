// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for English (`en`).
class AppLocalizationsEn extends AppLocalizations {
  AppLocalizationsEn([String locale = 'en']) : super(locale);

  @override
  String get assistantSessionBusy =>
      'The server is still processing a request. Wait a moment and retry.';

  @override
  String get assistantSessionExpired =>
      'This server session expired. Retry to start a fresh session.';

  @override
  String get assistantChatGuide => 'Ask a question or tap + to attach a file.';

  @override
  String get assistantPhotos => 'Photos';

  @override
  String get chatInterrupted => 'The reply was interrupted. Try again.';

  @override
  String get qwenKey => 'Phone token';

  @override
  String get qwenNotice =>
      'Your phone token is saved in secure storage. Moltaqa receives your prompt and files over HTTPS.';

  @override
  String get qwenDenied => 'Access denied. Check your phone token.';

  @override
  String get qwenContext =>
      'Chat mentions are unavailable with this assistant connection.';

  @override
  String get qwenLimit => 'Shorten the prompt or select fewer chats.';

  @override
  String get qwenUse => 'Save token';

  @override
  String get assistantSending => 'Sending…';

  @override
  String get assistantReading => 'Reading context…';

  @override
  String get assistantPreparing => 'Preparing a reply…';

  @override
  String get assistantVision =>
      'This server has image input disabled. Remove visual attachments or enable vision on the model server.';

  @override
  String get assistantFileError =>
      'Choose a supported image, document, or video. Limit uploads to 8 files or frames and 8 MiB.';

  @override
  String get assistantFrames => 'Videos share three frames without audio.';

  @override
  String get assistantDescribe => 'Describe the attached content.';

  @override
  String get assistantEmptyChat => 'No recent chats';

  @override
  String get assistantTitle => 'AI assistant';

  @override
  String get assistantWelcome => 'How can I help?';

  @override
  String get assistantGuide =>
      'Type @ to include a chat or tap + to attach a photo, video, or file.';

  @override
  String get assistantMention => 'Mention a chat';

  @override
  String get assistantPrompt => 'Ask the assistant';

  @override
  String get assistantNew => 'New conversation';

  @override
  String get assistantUnavailable =>
      'The assistant is unavailable. Try again later.';

  @override
  String get assistantLoadError => 'Couldn’t load chats.';

  @override
  String get assistantNoChats => 'No matching chats';

  @override
  String get assistantThinking => 'Thinking…';

  @override
  String get assistantSummary => 'Summarize recent messages';

  @override
  String get assistantActions => 'List the action items';

  @override
  String get appTitle => 'Nexus';

  @override
  String get retry => 'Retry';

  @override
  String get cancel => 'Cancel';

  @override
  String get close => 'Close';

  @override
  String get back => 'Back';

  @override
  String get done => 'Done';

  @override
  String get save => 'Save';

  @override
  String get reset => 'Reset';

  @override
  String get seeAll => 'See all';

  @override
  String get showLess => 'Show less';

  @override
  String showAllCount(int count) {
    return 'Show all ($count)';
  }

  @override
  String get somethingWentWrong => 'Something went wrong.';

  @override
  String get somethingWentWrongTryAgain =>
      'Something went wrong. Please try again.';

  @override
  String get notifications => 'Notifications';

  @override
  String get tabHome => 'Home';

  @override
  String get tabWorkspaces => 'Workspaces';

  @override
  String get tabChats => 'Chats';

  @override
  String helloName(String name) {
    return 'Hello, $name';
  }

  @override
  String get helloNoName => 'Hello!';

  @override
  String get readyToExcel => 'Ready to excel today?';

  @override
  String get allCaughtUp => 'You’re all caught up';

  @override
  String get noDeadlinesNow =>
      'No deadlines right now. New tasks will show up here.';

  @override
  String deadlinesDueSoon(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count deadlines due soon',
      one: '1 deadline due soon',
    );
    return '$_temp0';
  }

  @override
  String deadlinesOverdueTitle(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count overdue deadlines',
      one: '1 overdue deadline',
    );
    return '$_temp0';
  }

  @override
  String deadlinesUpcoming(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count upcoming deadlines',
      one: '1 upcoming deadline',
    );
    return '$_temp0';
  }

  @override
  String overdueCount(int count) {
    return '$count overdue';
  }

  @override
  String dueSoonCount(int count) {
    return '$count due soon';
  }

  @override
  String deadlinesCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count deadlines',
      one: '1 deadline',
    );
    return '$_temp0';
  }

  @override
  String workspacesCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count workspaces',
      one: '1 workspace',
    );
    return '$_temp0';
  }

  @override
  String nextTaskSummary(String task, String deadlines, String workspaces) {
    return 'Next: $task · $deadlines across $workspaces';
  }

  @override
  String nextTask(String task) {
    return 'Next: $task';
  }

  @override
  String get nextDeadline => 'Next deadline';

  @override
  String get yourWorkspaces => 'Your workspaces';

  @override
  String get noWorkspacesYet =>
      'No workspaces yet. Join one with a code or create your own.';

  @override
  String get upcomingDeadlines => 'Upcoming deadlines';

  @override
  String get openTask => 'Open task';

  @override
  String get announcements => 'Announcements';

  @override
  String get noNewAnnouncements => 'No new announcements right now.';

  @override
  String get openAnnouncement => 'Open announcement';

  @override
  String get stageDraft => 'Draft';

  @override
  String get stagePublished => 'Published';

  @override
  String get stageClosed => 'Closed';

  @override
  String get stageTodo => 'To do';

  @override
  String get stageDueSoon => 'Due soon';

  @override
  String get stageOverdue => 'Overdue';

  @override
  String get stageSubmitted => 'Submitted';

  @override
  String get stageGraded => 'Reviewed';

  @override
  String get stageReturned => 'Returned';

  @override
  String get timeJustNow => 'Just now';

  @override
  String timeMinutesAgo(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count min ago',
      one: '1 min ago',
    );
    return '$_temp0';
  }

  @override
  String timeHoursAgo(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count hours ago',
      one: '1 hour ago',
    );
    return '$_temp0';
  }

  @override
  String get timeYesterday => 'Yesterday';

  @override
  String timeDaysAgo(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count days ago',
      one: '1 day ago',
    );
    return '$_temp0';
  }

  @override
  String timeHoursLeft(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count hours left',
      one: '1 hour left',
      zero: 'Less than an hour left',
    );
    return '$_temp0';
  }

  @override
  String timeDaysLeft(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count days left',
      one: '1 day left',
    );
    return '$_temp0';
  }

  @override
  String dueOn(String date) {
    return 'Due $date';
  }

  @override
  String pointsCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count points',
      one: '1 point',
      zero: 'No points',
    );
    return '$_temp0';
  }

  @override
  String get privacySubtitle => 'Who sees your avatar and email';

  @override
  String get errorSessionExpired =>
      'Your session has ended. Please sign in again.';

  @override
  String get errorNoPermission => 'You don’t have permission to do that.';

  @override
  String get errorNotFound =>
      'We couldn’t find that. It may have been removed.';

  @override
  String get errorConflict => 'That already exists or was already done.';

  @override
  String get errorTryAgainLater =>
      'The server is busy. Please try again in a moment.';

  @override
  String get errorServer =>
      'The server ran into a problem. Please try again later.';

  @override
  String get errorWrongCode =>
      'That code isn\'t right. Check it and try again.';

  @override
  String get errorAccountNotFound =>
      'We couldn\'t find an account with these details.';

  @override
  String get errorAccountDeleted =>
      'This account was deleted. Restore it to sign in again.';

  @override
  String get errorInvalidEmailOrPhone =>
      'Check the email or phone number and try again.';

  @override
  String otpRetryInSeconds(int count) {
    return 'Too many attempts. You can try again in $count s.';
  }

  @override
  String otpRetryInMinutes(int count) {
    return 'Too many attempts. You can try again in $count min.';
  }

  @override
  String otpNewCodeSent(String email) {
    return 'A new code was sent to $email.';
  }

  @override
  String get errorUsernameTaken =>
      'This username is already taken. Choose another one.';

  @override
  String get errorUsernameCharacters =>
      'A username can only contain English letters, numbers and underscores.';

  @override
  String get errorUsernameTooLong =>
      'This username is too long. Shorten it and try again.';

  @override
  String get errorDisplayNameTooLong =>
      'This name is too long. Shorten it and try again.';

  @override
  String get errorBioTooLong =>
      'Your bio is too long. Shorten it and try again.';

  @override
  String get errorBirthDateFuture =>
      'The date of birth can\'t be in the future.';

  @override
  String get errorNoChangesToSave => 'There are no changes to save.';

  @override
  String get notificationNewMessage => 'New message';

  @override
  String notificationNewMessages(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count new messages',
      one: 'New message',
    );
    return '$_temp0';
  }

  @override
  String get errorNetwork =>
      'Couldn’t reach the server. Check your connection and try again.';

  @override
  String get joinWorkspace => 'Join workspace';

  @override
  String get joinCodeHelp => 'Ask a workspace admin for the code.';

  @override
  String get joinCodeLabel => '8-character join code';

  @override
  String get join => 'Join';

  @override
  String get joinCodeNotFound =>
      'No workspace uses this code. Check it with the workspace admin.';

  @override
  String get joinAlreadyMember => 'You’re already a member of this workspace.';

  @override
  String joinedWorkspace(String name) {
    return 'Joined $name.';
  }

  @override
  String createWorkspaceFailed(String reason) {
    return 'Couldn’t create the workspace. $reason';
  }

  @override
  String createdWorkspace(String name) {
    return 'Created $name.';
  }

  @override
  String get errorUploadUnavailable =>
      'File uploads aren’t available right now. Please try again later.';

  @override
  String get errorUploadFailed => 'Couldn’t upload the file. Please try again.';

  @override
  String get errorDownloadFailed => 'Couldn’t open the file. Please try again.';

  @override
  String get messageStillSending =>
      'This message is still being sent. Try again in a moment.';

  @override
  String get messageAlreadyDeleted => 'This message was already deleted.';

  @override
  String get messageCannotDelete => 'This message can no longer be deleted.';

  @override
  String get couldNotDeleteMessage => 'Couldn’t delete the message.';

  @override
  String get ok => 'OK';

  @override
  String get leaveWorkspace => 'Leave workspace';

  @override
  String get leave => 'Leave';

  @override
  String get leaveWorkspaceMember =>
      'You will lose access until you join again with the invite code.';

  @override
  String get leaveWorkspaceAdmin =>
      'Another admin will keep running this workspace.';

  @override
  String get promoteAdminFirstTitle => 'Promote an admin first';

  @override
  String get promoteAdminFirst =>
      'You’re the only admin. Make another member an admin from their ⋮ menu, then leave.';

  @override
  String get onlyMemberCannotLeave =>
      'You’re the only member. To close this workspace, delete it from the workspace menu instead.';

  @override
  String get attachTitle => 'Attach';

  @override
  String get attachCamera => 'Camera';

  @override
  String get attachCameraCaption => 'Take a photo';

  @override
  String get attachGallery => 'Gallery';

  @override
  String get attachGalleryCaption => 'Photos and videos';

  @override
  String get attachDocument => 'Document';

  @override
  String get attachDocumentCaption => 'PDF, Office files and more';

  @override
  String get couldNotReadFile => 'Couldn’t read the file.';

  @override
  String get couldNotOpenCamera => 'Couldn’t open the camera.';

  @override
  String get attachFile => 'Attach file';

  @override
  String unreadMessagesCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count unread messages',
      one: '1 unread message',
      zero: 'No unread messages',
    );
    return '$_temp0';
  }

  @override
  String get tabChatTitle => 'Chat';

  @override
  String itemsCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count items',
      one: '1 item',
      zero: 'No items',
    );
    return '$_temp0';
  }

  @override
  String searchMatchPosition(int index, int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count matches',
      one: '1 match',
    );
    return '$index of $_temp0';
  }

  @override
  String get searchMessages => 'Messages';

  @override
  String get searchLocalEmpty => 'No matches in downloaded messages';

  @override
  String searchNothingFound(String query) {
    return 'No results for “$query”';
  }

  @override
  String get searchNothingFoundBody =>
      'We looked in your chats and in the messages saved on this phone.';

  @override
  String get searchUnavailable => 'Message no longer available';

  @override
  String get searchUnknownSender => 'Unknown sender';

  @override
  String get searchNoMatches => 'No matching messages';

  @override
  String commentsCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count comments',
      one: '1 comment',
      zero: 'No comments',
    );
    return '$_temp0';
  }

  @override
  String membersCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count members',
      one: '1 member',
    );
    return '$_temp0';
  }

  @override
  String selectedCount(int count) {
    return '$count selected';
  }

  @override
  String studentsCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count members',
      one: '1 member',
    );
    return '$_temp0';
  }

  @override
  String instructorsCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count managers',
      one: '1 manager',
    );
    return '$_temp0';
  }

  @override
  String pendingOfflineCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count messages waiting to send',
      one: '1 message waiting to send',
    );
    return '$_temp0';
  }

  @override
  String workspacesActiveArchived(int active, int archived) {
    return '$active active · $archived archived';
  }

  @override
  String get loadingWorkspaces => 'Loading your workspaces…';

  @override
  String dueSoonAndAnnouncements(String dueSoon, String announcements) {
    return '$dueSoon · $announcements';
  }

  @override
  String announcementsCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count announcements',
      one: '1 announcement',
      zero: 'No announcements',
    );
    return '$_temp0';
  }

  @override
  String dueSoonTasksCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count tasks due soon or overdue',
      one: '1 task due soon or overdue',
      zero: 'Nothing due soon',
    );
    return '$_temp0';
  }

  @override
  String get manageRoles => 'manage roles';

  @override
  String get moreActions => 'More actions';

  @override
  String get activity => 'Activity';

  @override
  String get activityIntro =>
      'Deadlines and announcements from your workspaces.';

  @override
  String get couldNotLoadNotifications => 'Couldn’t load notifications';

  @override
  String get notificationsEmpty =>
      'Upcoming deadlines and new announcements will show up here.';

  @override
  String get dueSoonSection => 'Due soon & overdue';

  @override
  String get pinned => 'Pinned';

  @override
  String get visibilityPublic => 'Public';

  @override
  String get visibilityPrivate => 'Private';

  @override
  String todayAt(String time) {
    return 'Today · $time';
  }

  @override
  String get stripOverdue =>
      'The deadline has passed and nothing was submitted.';

  @override
  String get stripGraded => 'Reviewed — see the feedback';

  @override
  String get stripReturned => 'Returned — update your work';

  @override
  String get stripSubmitted => 'Submitted — awaiting feedback';

  @override
  String get stripNotSubmitted => 'Not submitted yet';

  @override
  String get tabAllTasks => 'All tasks';

  @override
  String get editTask => 'Edit task';

  @override
  String get editTaskCaption => 'Title, deadline, points, visibility, files';

  @override
  String get publishTask => 'Publish';

  @override
  String get publishTaskCaption => 'Members can see it and submit work';

  @override
  String get viewSubmissions => 'View submissions';

  @override
  String get viewSubmissionsCaption => 'Review work and send it back';

  @override
  String get deleteTask => 'Delete task';

  @override
  String get deleteTaskCaption => 'The task and its comments will be removed';

  @override
  String get statDraft => 'Draft';

  @override
  String get statPublished => 'Published';

  @override
  String get statToDo => 'To do';

  @override
  String get statCompleted => 'Completed';

  @override
  String openTasksCount(int count) {
    return '$count open';
  }

  @override
  String get tasksAndAssignments => 'Tasks & Assignments';

  @override
  String get manageDeadlines => 'Manage deadlines and tasks';

  @override
  String get postUpdates => 'Post updates for members';

  @override
  String get recentUpdates => 'Recent updates from your managers';

  @override
  String get members => 'Members';

  @override
  String get explore => 'Explore';

  @override
  String get workspaceOverview => 'Workspace overview';

  @override
  String toDoCount(int count) {
    return '$count to do';
  }

  @override
  String get viewDeadlinesSubmit => 'View deadlines and submit work';

  @override
  String get subTabAll => 'All';

  @override
  String get subTabGraded => 'Reviewed';

  @override
  String get subTabNotGraded => 'To review';

  @override
  String get subTabNotSubmitted => 'Missing';

  @override
  String get subStatSubmitted => 'Submitted';

  @override
  String get subStatGraded => 'Reviewed';

  @override
  String get subStatTotalSubmissions => 'Submissions';

  @override
  String get subRingSubmitted => 'submitted';

  @override
  String get subRingGraded => 'reviewed';

  @override
  String subOfStudents(int submitted, int students) {
    return '$submitted of $students';
  }

  @override
  String get subNoneNotSubmitted => 'Everyone has submitted';

  @override
  String get subNoneNotSubmittedBody =>
      'Every member of this workspace handed in this task.';

  @override
  String get subMembersUnavailable =>
      'Couldn’t load the member list, so members who haven’t submitted aren’t shown.';

  @override
  String get subNoGraded => 'No reviewed submissions';

  @override
  String get subNoGradedBody => 'Submissions you review will appear here.';

  @override
  String get subNoUngraded => 'Nothing left to review';

  @override
  String get subNoUngradedBody => 'All submissions have been reviewed.';

  @override
  String get subNoneYet => 'No submissions yet';

  @override
  String get subNoneYetBody =>
      'Members’ submissions will appear here once they’ve been submitted.';

  @override
  String get couldNotLoadSubmissions => 'Couldn’t load submissions';

  @override
  String get submissionManagement => 'Submission management';

  @override
  String get errorFileTooLarge => 'This file is too large to upload.';

  @override
  String get yourSessionHasExpiredPleaseLog =>
      'Your session has expired. Please log in again.';

  @override
  String get noWorkspacesFound => 'No workspaces found';

  @override
  String get joinOneWithACodeOr => 'Join one with a code or create your own.';

  @override
  String get addAWorkspace => 'Add a workspace';

  @override
  String get enterACodeFromYourInstructor =>
      'Enter a code from a workspace admin';

  @override
  String get create => 'Create';

  @override
  String get startANewWorkspaceAndInvite =>
      'Start a new workspace and invite others';

  @override
  String get couldNotRefreshWorkspaces => 'Could not refresh workspaces';

  @override
  String get joinOrCreateAWorkspace => 'Join or create a workspace';

  @override
  String get noConversationsFound => 'No conversations found.';

  @override
  String get tryAnotherNameOrStartA => 'Try another name or start a new chat.';

  @override
  String get youReOfflineShowingSavedChats =>
      'You’re offline. Showing saved chats.';

  @override
  String get couldNotLoadChats => 'Could not load chats';

  @override
  String get newConversation => 'New Conversation';

  @override
  String get searchConversations => 'Search conversations...';

  @override
  String get filter => 'Filter';

  @override
  String get profile => 'Profile';

  @override
  String get couldNotLoadYourProfile => 'Could not load your profile';

  @override
  String get logOut => 'Log out';

  @override
  String get areYouSureYouWantTo => 'Are you sure you want to log out?';

  @override
  String get editProfile => 'Edit profile';

  @override
  String get friends => 'Friends';

  @override
  String get followers => 'Followers';

  @override
  String get following => 'Following';

  @override
  String get posts => 'Posts';

  @override
  String get privacyVisibility => 'Privacy & Visibility';

  @override
  String get logOut2 => 'Log Out';

  @override
  String get youCanSignBackInAny => 'You can sign back in any time';

  @override
  String get editProfile2 => 'Edit Profile';

  @override
  String get deactivateAccount => 'Deactivate Account';

  @override
  String get deactivate => 'Deactivate';

  @override
  String get changeProfilePhoto => 'Change profile photo';

  @override
  String get displayName => 'Display Name';

  @override
  String get yourName => 'Your name';

  @override
  String get username => 'Username';

  @override
  String get username2 => 'username';

  @override
  String get bio => 'Bio';

  @override
  String get tellPeopleALittleAboutYourself =>
      'Tell people a little about yourself';

  @override
  String get dateOfBirth => 'Date of Birth';

  @override
  String get couldNotLoadYourProfile2 => 'Could not load your profile.';

  @override
  String get profilePhotoUpdated => 'Profile photo updated.';

  @override
  String get couldNotOpenThisPhoto => 'Could not open this photo.';

  @override
  String get displayNameCannotBeEmpty => 'Display name cannot be empty.';

  @override
  String get usernameCannotBeEmpty => 'Username cannot be empty.';

  @override
  String get bioCannotBeLongerThan150 =>
      'Bio cannot be longer than 150 characters.';

  @override
  String get profileSavedSuccessfully => 'Profile saved successfully.';

  @override
  String get couldNotSaveYourProfile => 'Could not save your profile.';

  @override
  String get couldNotDetermineYourAccountContact =>
      'Could not determine your account contact info. Please try again.';

  @override
  String get couldNotStartAccountDeactivation =>
      'Could not start account deactivation.';

  @override
  String get accountActions => 'Account Actions';

  @override
  String get privacyVisibility2 => 'Privacy & visibility';

  @override
  String get couldNotLoadPrivacySettings => 'Could not load privacy settings';

  @override
  String get yourDigitalFootprint => 'Your digital footprint';

  @override
  String get chooseWhoCanSeeThisInformation =>
      'Choose who can see this information.';

  @override
  String get profileAvatar => 'Profile avatar';

  @override
  String get phoneNumber => 'Phone number';

  @override
  String get emailAddress => 'Email address';

  @override
  String get readReceipts => 'Read receipts';

  @override
  String get discoverability => 'Discoverability';

  @override
  String get allowUsersToFindYouBy =>
      'Allow users to find you by searching your @username.';

  @override
  String get couldNotSaveThisSetting => 'Could not save this setting.';

  @override
  String get profileVisibility => 'Profile visibility';

  @override
  String get interactions => 'Interactions';

  @override
  String get recordingVoiceMessage => 'Recording voice message...';

  @override
  String get retryAll => 'Retry all';

  @override
  String get stickers => 'Stickers';

  @override
  String get message => 'Message';

  @override
  String get cancelRecording => 'Cancel recording';

  @override
  String get sendVoiceMessage => 'Send voice message';

  @override
  String playbackSpeed(String speed) {
    return 'Playback speed: $speed';
  }

  @override
  String get pauseRecording => 'Pause recording';

  @override
  String get continueRecording => 'Continue recording';

  @override
  String get recordingPausedAndSaved => 'The recording was paused and saved.';

  @override
  String get cannotRecordDuringCall => 'You can’t record during a call.';

  @override
  String get cancelReply => 'Cancel reply';

  @override
  String get couldNotOpenTheCoverImage => 'Could not open the cover image.';

  @override
  String get createWorkspace => 'Create workspace';

  @override
  String get aSpaceForYourCourseClub =>
      'A space for your team, project or department.';

  @override
  String get tapToUploadCover => 'Tap to upload cover';

  @override
  String get eGAdvancedPhysics101 => 'e.g. Marketing team';

  @override
  String get whatIsThisWorkspaceFor => 'What is this workspace for?';

  @override
  String get workspaceName => 'Workspace name';

  @override
  String get description => 'Description';

  @override
  String get coverImage => 'Cover image';

  @override
  String get cropProfilePhoto => 'Crop profile photo';

  @override
  String get dragToMovePinchToZoom => 'Drag to move · Pinch to zoom';

  @override
  String get unreadMessagesHint => 'Unread messages';

  @override
  String get recentAnnouncements => 'Recent announcements';

  @override
  String get addComment => 'Add comment';

  @override
  String get noCommentsYet => 'No comments yet';

  @override
  String get beTheFirstToStartThe => 'Be the first to start the conversation.';

  @override
  String get deleteAnnouncement => 'Delete Announcement?';

  @override
  String get createAnnouncement => 'Create announcement';

  @override
  String get couldNotLoadAnnouncements => 'Could not load announcements';

  @override
  String get noAnnouncementsYet => 'No announcements yet';

  @override
  String get updatesFromYourInstructorsWillAppear =>
      'Updates from your managers will appear here.';

  @override
  String get loadMore => 'Load more';

  @override
  String get edit => 'Edit';

  @override
  String get pin => 'Pin';

  @override
  String get delete => 'Delete';

  @override
  String get deleteComment => 'Delete Comment?';

  @override
  String get thisActionCannotBeUndone => 'This action cannot be undone.';

  @override
  String get addAComment => 'Add a comment';

  @override
  String get couldNotGetADownloadUrl => 'Couldn’t prepare the download link.';

  @override
  String get couldNotOpenTheFile => 'Could not open the file.';

  @override
  String get noAppToOpenFile => 'No app on this phone can open this file.';

  @override
  String get announcementPosted => 'Announcement posted.';

  @override
  String get couldNotPostTheAnnouncement => 'Could not post the announcement.';

  @override
  String get announcementUpdated => 'Announcement updated.';

  @override
  String get couldNotUpdateTheAnnouncement =>
      'Could not update the announcement.';

  @override
  String get learnShareGrowTogether => 'Talk · Plan · Work together';

  @override
  String get gettingThingsReady => 'Getting things ready…';

  @override
  String get searchConversation => 'Search conversation';

  @override
  String get copyText => 'Copy text';

  @override
  String get readMore => 'Read more';

  @override
  String get openAttachment => 'Open attachment';

  @override
  String get makeSticker => 'Make sticker';

  @override
  String get retrySend => 'Retry send';

  @override
  String get reply => 'Reply';

  @override
  String get deleteMessage => 'Delete message';

  @override
  String get moreMessageActions => 'More message actions';

  @override
  String get couldNotLoadMessages => 'Could not load messages';

  @override
  String get jumpToLatest => 'Jump to latest';

  @override
  String get onlySentMessagesCanBeDeleted =>
      'Only messages that were sent can be deleted for you.';

  @override
  String get couldNotDeleteTheMessage => 'Could not delete the message.';

  @override
  String get originalMessageIsNotAvailable =>
      'Original message is not available.';

  @override
  String get originalMessageIsNotAvailableIn =>
      'Original message is not available in this chat.';

  @override
  String get couldNotSendTheSticker => 'Could not send the sticker.';

  @override
  String get openThePhotoFirstThenTry =>
      'Open the photo first, then try again.';

  @override
  String get savedToMyStickers => 'Saved to My stickers.';

  @override
  String get theStickerIsStillLoadingTry =>
      'The sticker is still loading, try again.';

  @override
  String get couldNotUpdateFavourites => 'Could not update favourites.';

  @override
  String get couldNotReadTheFile => 'Could not read the file.';

  @override
  String get loadingVideo => 'Loading video...';

  @override
  String get videoIsNotAvailableYet => 'Video is not available yet.';

  @override
  String get microphonePermissionIsRequiredToRecord =>
      'Microphone permission is required to record voice.';

  @override
  String get couldNotStartVoiceRecording => 'Could not start voice recording.';

  @override
  String get couldNotFinishVoiceRecording =>
      'Could not finish voice recording.';

  @override
  String get voiceRecordingDiscarded => 'Voice recording discarded.';

  @override
  String get noVoiceFileWasCreated => 'No voice file was created.';

  @override
  String get theVoiceRecordingIsEmptyIf =>
      'The voice recording is empty. Check that your microphone works and try again.';

  @override
  String get voiceMessageIsStillPreparing =>
      'Voice message is still preparing.';

  @override
  String get couldNotPlayVoiceMessageIf =>
      'Couldn’t play the voice message. Check your volume and try again.';

  @override
  String get localFileNoLongerExistsCannot =>
      'The file is no longer on this device, so it can’t be sent again.';

  @override
  String get conversationInformation => 'Conversation information';

  @override
  String get dangerZone => 'Danger zone';

  @override
  String get sticker => 'Sticker';

  @override
  String get removeMember => 'Remove member?';

  @override
  String get remove => 'Remove';

  @override
  String get deleteConversation => 'Delete conversation?';

  @override
  String get thisWillPermanentlyDeleteThisConversation =>
      'This will permanently delete this conversation for all members. This action cannot be undone.';

  @override
  String get conversationInfo => 'Conversation info';

  @override
  String get email => 'Email';

  @override
  String get phone => 'Phone';

  @override
  String get title => 'Title';

  @override
  String get update => 'Update';

  @override
  String get addMember => 'Add member';

  @override
  String get makeAdmin => 'Make admin';

  @override
  String get makeMember => 'Make member';

  @override
  String get you => 'You';

  @override
  String get changeRoleOrRemove => 'Change role or remove';

  @override
  String get titleCannotBeEmpty => 'Title cannot be empty.';

  @override
  String get conversationInformationUpdated =>
      'Conversation information updated.';

  @override
  String get couldNotRenderImage => 'Could not render image';

  @override
  String get imagePreviewNotAvailable => 'Image preview not available';

  @override
  String get searchSharedContent => 'Search shared content…';

  @override
  String get open => 'Open';

  @override
  String get copyLink => 'Copy link';

  @override
  String get openInExternalViewer => 'Open in external viewer';

  @override
  String get couldNotOpenLink => 'Could not open link.';

  @override
  String get yourAccountHasBeenDeleted => 'Your account has been deleted.';

  @override
  String get confirmDeletion => 'Confirm deletion';

  @override
  String get nexus => 'Nexus';

  @override
  String get academicSystem => 'Team workspace';

  @override
  String get signInWithYourUniversityCredentials =>
      'Sign in with your work email';

  @override
  String get restoreMyAccount => 'Restore my account';

  @override
  String get studentUniversityEdu => 'name@company.com';

  @override
  String get continueAction => 'Continue';

  @override
  String get universityEmail => 'Work email';

  @override
  String get editSubmission => 'Edit submission';

  @override
  String get myWork => 'My work';

  @override
  String get saveChanges => 'Save changes';

  @override
  String get couldNotLoadYourSubmission => 'Could not load your submission';

  @override
  String get addAtLeastOneFile => 'Add at least one file';

  @override
  String get youNeedAtLeastOneAttachment =>
      'You need at least one attachment before you can save.';

  @override
  String get addAttachment => 'Add attachment';

  @override
  String get tapToAddAnotherFileTo =>
      'Tap to add another file to your submission.';

  @override
  String get download => 'Download';

  @override
  String get replace => 'Replace';

  @override
  String get thisSubmissionHasBeenGradedAnd =>
      'This submission has been reviewed and is now read-only.';

  @override
  String get lockedDeadlinePassed => 'Locked — Deadline passed';

  @override
  String get theDeadlineHasPassedThisSubmission =>
      'The deadline has passed. This submission is now read-only.';

  @override
  String get loading => 'Loading…';

  @override
  String get pleaseWaitWhileYourSubmissionLoads =>
      'Please wait while your submission loads.';

  @override
  String get couldNotUploadTheFile => 'Could not upload the file.';

  @override
  String get thisFileHasNoAssetId => 'This file hasn’t finished uploading yet.';

  @override
  String get couldNotResolveTheDownloadLink =>
      'Could not resolve the download link.';

  @override
  String get couldNotDownloadTheFile => 'Could not download the file.';

  @override
  String get couldNotUpdateTheSubmission => 'Could not update the submission.';

  @override
  String get existingSubmission => 'Existing submission';

  @override
  String get saveGrade => 'Save score';

  @override
  String get attachments => 'Attachments';

  @override
  String get noAttachments => 'No attachments';

  @override
  String get noSubmissionsYet => 'No submissions yet.';

  @override
  String get myWork2 => 'My Work';

  @override
  String get uploadSubmission => 'Upload Submission';

  @override
  String get addAtLeastOneFileTo => 'Add at least one file to submit.';

  @override
  String get note => 'Note';

  @override
  String get noteIsKeptOnThisScreen =>
      'The note stays on this screen and isn’t sent with your submission.';

  @override
  String get mySubmission => 'My Submission';

  @override
  String get gradeFeedback => 'Score & feedback';

  @override
  String get theDeadlineHasPassedYouCan =>
      'The deadline has passed. You can no longer submit or edit your work.';

  @override
  String get noFilesAttachedYetAddAt =>
      'No files attached yet. Add at least one to continue.';

  @override
  String get grade => 'Score';

  @override
  String get feedbackOptional => 'Feedback (optional)';

  @override
  String get addANoteForYourInstructor => 'Add a note for the reviewer...';

  @override
  String get addAtLeastOneAttachment => 'Add at least one attachment.';

  @override
  String get submissionReturnedByYourInstructorUpdate =>
      'Your submission was sent back for changes. Update it.';

  @override
  String get draftSaved => 'Draft saved.';

  @override
  String get couldNotSubmitTheTask => 'Could not submit the task.';

  @override
  String get couldNotLoadTheSubmissions => 'Could not load the submissions.';

  @override
  String get enterAValidGrade => 'Enter a valid score.';

  @override
  String get gradeSaved => 'Score saved.';

  @override
  String get couldNotGradeTheSubmission => 'Could not review the submission.';

  @override
  String get invalidDownloadLink => 'Invalid download link.';

  @override
  String get shareThisCodeSoClassmatesCan =>
      'Share this code so teammates can join this workspace.';

  @override
  String get codeCopied => 'Code copied';

  @override
  String get removeMember2 => 'Remove member';

  @override
  String get workspaceMembers => 'Workspace members';

  @override
  String get invite => 'Invite';

  @override
  String get code => 'Code';

  @override
  String get couldNotLoadMembers => 'Could not load members';

  @override
  String get noMembersYet => 'No members yet';

  @override
  String get shareTheWorkspaceCodeSoClassmates =>
      'Share the workspace code so teammates can join.';

  @override
  String get memberActions => 'Member actions';

  @override
  String get makeModerator => 'Make moderator';

  @override
  String get nameUniversityEdu => 'name@company.com';

  @override
  String get role => 'Role';

  @override
  String get add => 'Add';

  @override
  String get workspaceCode => 'Workspace code';

  @override
  String get copyCode => 'Copy code';

  @override
  String get confirmMember => 'Confirm member';

  @override
  String get newConversation2 => 'New conversation';

  @override
  String get direct => 'Direct';

  @override
  String get group => 'Group';

  @override
  String get eGSeniorSeminarCohortB => 'e.g., Senior Seminar Cohort B';

  @override
  String get summaryOfObjectivesTopicFocusOr =>
      'Summary of objectives, topic focus, or collaboration scope...';

  @override
  String get searchUsersByNameOrUsername =>
      'Search users by name or username...';

  @override
  String get conversationType => 'Conversation type';

  @override
  String get suggestedUsers => 'Suggested users';

  @override
  String get verifyCode => 'Verify code';

  @override
  String get accountRestoredSuccessfully => 'Account restored successfully.';

  @override
  String get confirmRestore => 'Confirm restore';

  @override
  String get enterYourUniversityEmailToReactivate =>
      'Enter your work email to reactivate your account';

  @override
  String get sendRestoreCode => 'Send restore code';

  @override
  String get couldNotOpenThePhoto => 'Could not open the photo.';

  @override
  String get couldNotCreateTheSticker => 'Could not create the sticker.';

  @override
  String get pinchToZoomAndDragTo =>
      'Pinch to zoom and drag to move the photo.';

  @override
  String get shape => 'Shape';

  @override
  String get stickerShapeRounded => 'Rounded';

  @override
  String get stickerShapeCircle => 'Circle';

  @override
  String get stickerShapeFull => 'Full';

  @override
  String get whiteOutline => 'White outline';

  @override
  String get caption => 'Caption';

  @override
  String get createSticker => 'Create sticker';

  @override
  String get addTextOptional => 'Add text (optional)';

  @override
  String get saveSend => 'Save & send';

  @override
  String get preparingPreviews => 'Preparing previews…';

  @override
  String get noImagesToImport => 'No images to import.';

  @override
  String get savePack => 'Save Pack';

  @override
  String get myPack => 'My pack';

  @override
  String get frameSticker => 'Frame sticker';

  @override
  String get reviewStickerPack => 'Review sticker pack';

  @override
  String get packName => 'Pack name';

  @override
  String get unreadableImage => 'Unreadable image';

  @override
  String get noAttachments2 => 'No attachments.';

  @override
  String get gradeSubmission => 'Review submission';

  @override
  String get score => 'Score';

  @override
  String get enterScore => 'Enter score';

  @override
  String get feedbackComments => 'Feedback comments';

  @override
  String get addConstructiveFeedback => 'Add constructive feedback...';

  @override
  String get submitGrade => 'Submit review';

  @override
  String get couldNotLoadMoreSubmissions => 'Could not load more submissions.';

  @override
  String get submissionGraded => 'Submission reviewed.';

  @override
  String get toUpdateYourFilesUseEdit =>
      'To update your files, use “Edit submission” from the task menu (⋮).';

  @override
  String get deliverTask => 'Publish task';

  @override
  String get deliverThisTaskToAllMembers =>
      'Publish this task to all members? They will be able to submit their work.';

  @override
  String get deliver => 'Publish';

  @override
  String get taskDetails => 'Task details';

  @override
  String get uploadFiles => 'Upload files';

  @override
  String get upTo50mbEach => 'Up to 50MB each';

  @override
  String get removeFile => 'Remove file';

  @override
  String get deadlinePassed => 'Deadline passed';

  @override
  String get theDeadlineHasPassedYouCan2 =>
      'The deadline has passed. You can no longer submit.';

  @override
  String get returnedByYourInstructor => 'Sent back for changes.';

  @override
  String get submissionSent => 'Submission sent.';

  @override
  String get theDeadlineHasPassedThisSubmission2 =>
      'The deadline has passed — this submission can no longer be updated.';

  @override
  String get addAtLeastOneFileBefore =>
      'Add at least one file before submitting.';

  @override
  String get thisTaskIsAlreadyDelivered => 'This task is already published.';

  @override
  String get couldNotDeliverTheTask => 'Couldn’t publish the task.';

  @override
  String get deleteTask2 => 'Delete Task?';

  @override
  String get workspaceTasks => 'Workspace tasks';

  @override
  String get tasks => 'Tasks';

  @override
  String get newTask => 'New task';

  @override
  String get couldNotLoadTasks => 'Could not load tasks';

  @override
  String get loadMoreTasks => 'Load more tasks';

  @override
  String get createFirstTask => 'Create first task';

  @override
  String get updateYourFilesBeforeTheDeadline =>
      'Update your files before the deadline';

  @override
  String get taskActions => 'Task actions';

  @override
  String get taskDeliveredToMembers => 'Task published to members.';

  @override
  String get comments => 'Comments';

  @override
  String get saveAsDraft => 'Save as draft';

  @override
  String get newTaskPublishHint =>
      'Members can see this task only after you publish it.';

  @override
  String get taskSavedAsDraft =>
      'Saved as a draft. Publish it when you’re ready for members to see it.';

  @override
  String get taskSavedButNotPublished =>
      'Saved as a draft, but it couldn’t be published. Try again from the task’s menu (⋮).';

  @override
  String get couldNotCreateTheTask => 'Could not create the task.';

  @override
  String get taskDeleted => 'Task deleted.';

  @override
  String get couldNotDeleteTheTask => 'Could not delete the task.';

  @override
  String get taskUpdated => 'Task updated.';

  @override
  String get couldNotUpdateTheTask => 'Could not update the task.';

  @override
  String get workspaceActions => 'Workspace actions';

  @override
  String get retrySavingWorkspaceChanges => 'Retry saving workspace changes';

  @override
  String get deleteWorkspace => 'Delete Workspace';

  @override
  String get thisPermanentlyDeletesTheWorkspaceMembers =>
      'This permanently deletes the workspace, members, tasks, and announcements. This cannot be undone.';

  @override
  String get leaveWorkspace2 => 'Leave Workspace';

  @override
  String get editWorkspace => 'Edit workspace';

  @override
  String get nameDescriptionAndCover => 'Name, description and cover';

  @override
  String get rejoinLaterWithTheInviteCode =>
      'Rejoin later with the invite code.';

  @override
  String get deleteWorkspace2 => 'Delete workspace';

  @override
  String get removesMembersTasksAndAnnouncements =>
      'Removes members, tasks and announcements.';

  @override
  String get archived => 'Archived';

  @override
  String get joinCodeCopied => 'Join code copied.';

  @override
  String get addMember2 => 'Add member?';

  @override
  String get searchByUsernameOrEmail => 'Search by username or email';

  @override
  String get chatBubbleColor => 'Chat bubble color';

  @override
  String get yourMessageBubblesInAllChats =>
      'Your message bubbles in all chats on this device.';

  @override
  String get sendAttachment => 'Send attachment?';

  @override
  String get send => 'Send';

  @override
  String get retrySend2 => 'Retry Send';

  @override
  String get deleteMessage2 => 'Delete Message';

  @override
  String get deleteMessage3 => 'Delete message?';

  @override
  String get deleteForEveryone => 'Delete for everyone';

  @override
  String get removesThisMessageForAllParticipants =>
      'Removes this message for all participants.';

  @override
  String get deleteForMe => 'Delete for me';

  @override
  String get thisMessageWasDeleted => 'This message was deleted';

  @override
  String get couldNotOpenTheLink => 'Could not open the link.';

  @override
  String get jumpToRepliedMessage => 'Jump to replied message';

  @override
  String get closeSearch => 'Close search';

  @override
  String get searchInThisConversation => 'Search in this conversation';

  @override
  String get adminModeratorAccessOnly => 'Admin/Moderator access only';

  @override
  String get enterTitle => 'Enter title...';

  @override
  String get content => 'Content';

  @override
  String get writeYourAnnouncement => 'Write your announcement...';

  @override
  String get pdfImagesAndDocumentsUpTo =>
      'PDF, images, and documents up to 50MB.';

  @override
  String get couldNotUploadTheFiles => 'Could not upload the files.';

  @override
  String get pickADeadlineInTheFuture => 'Pick a deadline in the future.';

  @override
  String get taskTitle => 'Task title';

  @override
  String get taskDescription => 'Task description';

  @override
  String get deadline => 'Deadline';

  @override
  String get deadlineMustBeInTheFuture => 'Deadline must be in the future.';

  @override
  String get points => 'Points';

  @override
  String get visibility => 'Visibility';

  @override
  String get downloadFile => 'Download file';

  @override
  String get pdfImagesAndDocumentsUpTo2 =>
      'PDF, images and documents up to 50MB';

  @override
  String get tapToChangeTheCover => 'Tap to change the cover';

  @override
  String get zoomOut => 'Zoom out';

  @override
  String get zoomIn => 'Zoom in';

  @override
  String get createTask => 'Create task';

  @override
  String get loading2 => 'Loading';

  @override
  String get fewerPoints => 'Fewer points';

  @override
  String get morePoints => 'More points';

  @override
  String get sendComment => 'Send comment';

  @override
  String get enterThe6DigitVerificationCode =>
      'Enter the 6-digit verification code we sent to';

  @override
  String get pasteCode => 'Paste code';

  @override
  String get resendCode => 'Resend code';

  @override
  String get verificationCode => 'Verification code';

  @override
  String get darkMode => 'Dark mode';

  @override
  String get appliesToEveryRedesignedScreen => 'Applies to the whole app';

  @override
  String get clearSearch => 'Clear search';

  @override
  String get couldNotOpenThoseFiles => 'Could not open those files.';

  @override
  String get deleteSticker => 'Delete sticker';

  @override
  String get deleteSticker2 => 'Delete sticker?';

  @override
  String get itWillBeRemovedFromThis => 'It will be removed from this device.';

  @override
  String get favourites => 'Favourites';

  @override
  String get recent => 'Recent';

  @override
  String get importPack => 'Import pack';

  @override
  String get deletePack => 'Delete pack';

  @override
  String get deleteAnnouncementBody =>
      'This action cannot be undone. All comments and attachments will also be removed.';

  @override
  String get deactivateConfirmBody =>
      'Are you sure you want to deactivate your account? You can restore it later by logging in again.';

  @override
  String get deactivateSubtitle =>
      'This will deactivate your account. You can restore it by logging in again.';

  @override
  String confirmAddMemberBody(String email) {
    return 'Is this the person you want to add for “$email”?';
  }

  @override
  String get couldNotOpenAutomatically => 'Could not open it automatically.';

  @override
  String typeAtLeastChars(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Type at least $count characters to search.',
      one: 'Type at least 1 character to search.',
    );
    return '$_temp0';
  }

  @override
  String get otpServerError =>
      'Something went wrong on our side. Please try again in a moment.';

  @override
  String get privacyIntro =>
      'Control who sees your personal information and activity across the network.';

  @override
  String get restoreIntro =>
      'We’ll send a 6-digit code. Your workspaces and chats come back exactly as you left them.';

  @override
  String get taskHasNoPoints =>
      'This task has no points set, so a score can’t be submitted until it has points.';

  @override
  String get deleteTaskBody =>
      'This action cannot be undone. The task and its comments will be removed.';

  @override
  String get deleteForMeBody =>
      'Removes it from your chat history on this device only. Other participants still see it.';

  @override
  String get cropAreaLabel =>
      'Photo crop area. Drag to move the photo, pinch to zoom.';

  @override
  String get noFavouritesYet =>
      'No favourites yet.\nLong-press any sticker and tap “Add to favourites”.';

  @override
  String get failedToLoadConversationMessages => 'Couldn’t load the messages.';

  @override
  String get chatError => 'Chat error';

  @override
  String get theMessageCouldNotBeDeleted => 'The message could not be deleted.';

  @override
  String get sendRefusedNotMember =>
      'You can’t send messages in this chat. You may no longer be a member.';

  @override
  String get sendRefusedChatGone => 'Not sent. This chat no longer exists.';

  @override
  String get couldNotSendTheMessage => 'Could not send the message.';

  @override
  String get addedToFavourites => 'Added to favourites.';

  @override
  String get removedFromFavourites => 'Removed from favourites.';

  @override
  String get attachment => 'Attachment';

  @override
  String get couldNotSendTheFile => 'Could not send the file.';

  @override
  String get video => 'Video';

  @override
  String get couldNotOpenTheVideo => 'Could not open the video.';

  @override
  String get couldNotSendTheVoiceMessage => 'Could not send the voice message.';

  @override
  String get today => 'Today';

  @override
  String get selectAction => 'Select';

  @override
  String get messageMenu => 'Message actions';

  @override
  String get closeSelection => 'Close selection';

  @override
  String get startTheConversation => 'Start the conversation';

  @override
  String get checkingForMessages => 'Checking for messages…';

  @override
  String get noMessagesYetPickAStarter =>
      'No messages yet. Pick a starter or write your own.';

  @override
  String get conversation => 'Conversation';

  @override
  String get unknownSender => 'Unknown sender';

  @override
  String get deleteUnavailable => 'Delete unavailable';

  @override
  String get messageIsNotSentYet => 'Message is not sent yet';

  @override
  String get removeFromFavourites => 'Remove from favourites';

  @override
  String get addToFavourites => 'Add to favourites';

  @override
  String get uploadFailed => 'Upload failed';

  @override
  String get notSent => 'Not sent';

  @override
  String get repliedMessage => 'Replied message';

  @override
  String get photoUnavailableTapToRetry => 'Photo unavailable · Tap to retry';

  @override
  String get preparingPhoto => 'Preparing photo…';

  @override
  String get loadingPhoto => 'Loading photo…';

  @override
  String get photoUploadFailed => 'Photo upload failed';

  @override
  String get uploadingPhoto => 'Uploading photo…';

  @override
  String get documentUploadFailed => 'Document upload failed';

  @override
  String get uploadingDocument => 'Uploading document...';

  @override
  String get pauseVoiceMessage => 'Pause voice message';

  @override
  String get playVoiceMessage => 'Play voice message';

  @override
  String get voiceUploadFailed => 'Voice upload failed';

  @override
  String get preparingVoiceUpload => 'Preparing voice upload...';

  @override
  String get videoUploadFailed => 'Video upload failed';

  @override
  String get uploadingVideo => 'Uploading video...';

  @override
  String get member => 'Member';

  @override
  String get couldNotOpenFile => 'Could not open file.';

  @override
  String get failedToDownloadFile => 'Couldn’t download the file.';

  @override
  String get groupMedia => 'Group media';

  @override
  String get trySearchingWithADifferentTerm =>
      'Try searching with a different term';

  @override
  String get stickersSentInThisChatWill =>
      'Stickers sent in this chat will appear here.';

  @override
  String get photosAndVideosSentInThis =>
      'Photos and videos sent in this chat will appear here.';

  @override
  String get noMatchingDocuments => 'No matching documents';

  @override
  String get noDocumentsSharedYet => 'No documents shared yet';

  @override
  String get pdfsSpreadsheetsAndFilesSentIn =>
      'PDFs, spreadsheets, and files sent in this chat will appear here.';

  @override
  String get noMatchingLinks => 'No matching links';

  @override
  String get noLinksSharedYet => 'No links shared yet';

  @override
  String get webLinksAndUrlsSentIn =>
      'Web links and URLs sent in this chat will appear here.';

  @override
  String get contact => 'Contact';

  @override
  String get couldNotLoadConversationDetails =>
      'Could not load conversation details.';

  @override
  String get sharedMedia => 'Shared media';

  @override
  String get couldNotUpdateTheConversation =>
      'Could not update the conversation.';

  @override
  String get couldNotRemoveTheMember => 'Could not remove the member.';

  @override
  String get couldNotChangeTheRole => 'Could not change the role.';

  @override
  String get couldNotDeleteTheConversation =>
      'Could not delete the conversation.';

  @override
  String get notAvailableOffline => 'Not available offline';

  @override
  String get sharedStickers => 'Shared stickers';

  @override
  String get mediaLinksAndDocs => 'Media, links and docs';

  @override
  String get deletingRemovesThisConversationAndIts =>
      'Deleting removes this conversation and its messages for all members.';

  @override
  String get deleteThisDirectConversationForBoth =>
      'Delete this direct conversation for both people.';

  @override
  String get deleteConversation2 => 'Delete conversation';

  @override
  String get noDueDate => 'No due date';

  @override
  String get noDeadline => 'No deadline';

  @override
  String get noDescriptionProvidedForThisTask =>
      'No description provided for this task.';

  @override
  String get thisTaskIsAlreadyDelivered2 => 'This task is already published.';

  @override
  String get readyToShare => 'Ready to share?';

  @override
  String get membersCanSeeItAndSubmit =>
      'Members can see it and submit their work.';

  @override
  String get membersCanTSeeThisTask =>
      'Members can’t see this task until you publish it.';

  @override
  String get file => 'File';

  @override
  String get submitTask => 'Submit task';

  @override
  String get resubmitSubmission => 'Resubmit Submission';

  @override
  String get submitSubmission => 'Submit Submission';

  @override
  String get submissionResubmitted => 'Submission resubmitted.';

  @override
  String get submissionSubmitted => 'Submission submitted.';

  @override
  String get student => 'Member';

  @override
  String get taskDetails2 => 'Task Details';

  @override
  String get noSubmissionTime => 'No submission time';

  @override
  String get gradeSubmission2 => 'Review submission';

  @override
  String get submitTask2 => 'Submit Task';

  @override
  String get resubmitUpdateSubmission => 'Resubmit / Update Submission';

  @override
  String get resubmit => 'Resubmit';

  @override
  String get submit => 'Submit';

  @override
  String get updateYourSubmittedWorkBeforeThe =>
      'Update your submitted work before the deadline.';

  @override
  String get newLabel => 'New';

  @override
  String get submittedFile => 'Submitted file';

  @override
  String get manageWorkspaceDeliverables => 'Manage the workspace’s tasks.';

  @override
  String get viewAndSubmitYourDeliverables =>
      'See your tasks and hand in your work.';

  @override
  String get noDrafts => 'No drafts';

  @override
  String get allCaughtUp2 => 'All caught up';

  @override
  String get newTasksStayHereUntilYou =>
      'New tasks stay here until you publish them.';

  @override
  String get noPendingTasksForYouRight => 'No pending tasks for you right now.';

  @override
  String get noTasksYet => 'No tasks yet';

  @override
  String get nothingHereYet => 'Nothing here yet';

  @override
  String get createYourFirstTaskToGet =>
      'Create your first task to get started.';

  @override
  String get tasksYouHaveSubmittedWillAppear =>
      'Tasks you have submitted will appear here.';

  @override
  String get tasksYourInstructorPublishesWillAppear =>
      'Tasks your managers publish will appear here.';

  @override
  String get task => 'Task';

  @override
  String get couldNotSaveTheWorkspaceChanges =>
      'Could not save the workspace changes.';

  @override
  String get restoreWorkspace => 'Restore Workspace';

  @override
  String get archiveWorkspace => 'Archive Workspace';

  @override
  String get restoreThisWorkspaceSoMembersCan =>
      'Restore this workspace so members can see it again?';

  @override
  String get archivedWorkspacesAreHiddenFromThe =>
      'Archived workspaces are hidden from the Active list. You can restore them later.';

  @override
  String get restore => 'Restore';

  @override
  String get archive => 'Archive';

  @override
  String get ifYouAreTheLastAdmin =>
      'If you’re the only admin, make someone else an admin before leaving.';

  @override
  String get restoreWorkspace2 => 'Restore workspace';

  @override
  String get archiveWorkspace2 => 'Archive workspace';

  @override
  String get showItInTheActiveList => 'Show it in the Active list again.';

  @override
  String get hiddenFromActiveRestoreItAny =>
      'Hidden from Active. Restore it any time.';

  @override
  String get regrade => 'Review again';

  @override
  String get couldNotCreateTheConversation =>
      'Could not create the conversation.';

  @override
  String get titleIsRequired => 'Title is required.';

  @override
  String get selectOneUser => 'Select one user';

  @override
  String get selectAtLeastTwoUsers => 'Select at least two users';

  @override
  String get searchForAUserToAdd => 'Search for a user to add.';

  @override
  String get noUsersFound => 'No users found.';

  @override
  String get admin => 'Admin';

  @override
  String get moderator => 'Moderator';

  @override
  String get staff => 'Staff';

  @override
  String get workspaceAnnouncements => 'Workspace announcements';

  @override
  String get pickADeadlineTime => 'Pick a deadline time';

  @override
  String get uploadedTapToOpen => 'Uploaded · Tap to open';

  @override
  String get tooManyAttemptsPleaseWaitA =>
      'Too many attempts. Please wait a moment and try again.';

  @override
  String get thisCodeHasExpiredRequestA =>
      'This code has expired. Request a new one below.';

  @override
  String get tooManyIncorrectAttemptsRequestA =>
      'Too many incorrect attempts. Request a new code below.';

  @override
  String get pleaseWaitALittleBeforeRequesting =>
      'Please wait a little before requesting another code.';

  @override
  String get noStickersHereYet => 'No stickers here yet.';

  @override
  String get editAnnouncement => 'Edit announcement';

  @override
  String get postAnnouncement => 'Post announcement';

  @override
  String get couldNotSearchUsers => 'Could not search users.';

  @override
  String get alreadyAMember => 'Already a member';

  @override
  String get applyFraming => 'Apply framing';

  @override
  String get couldNotSaveThePackTry => 'Could not save the pack. Try again.';

  @override
  String get active => 'Active';

  @override
  String get searchByNameOrInstructor => 'Search by name or manager';

  @override
  String get uploadingPhoto2 => 'Uploading photo...';

  @override
  String get tapThePhotoToChangeIt => 'Tap the photo to change it';

  @override
  String get selectDate => 'Select date';

  @override
  String get newUser => 'New User';

  @override
  String get noBioYet => 'No bio yet.';

  @override
  String get welcome => 'Welcome';

  @override
  String get confirmAccount => 'Confirm account';

  @override
  String get confirmingThisCodeWillPermanentlyDelete =>
      'Confirming this code will permanently delete your account.';

  @override
  String get noMessagesYet => 'No messages yet';

  @override
  String get top => 'Top';

  @override
  String get bottom => 'Bottom';

  @override
  String get visEveryone => 'Everyone';

  @override
  String get visFriends => 'Friends';

  @override
  String get visContacts => 'Contacts';

  @override
  String get visNobody => 'Nobody';

  @override
  String get tickPending => 'Pending';

  @override
  String get tickSent => 'Sent';

  @override
  String get tickDelivered => 'Delivered';

  @override
  String get tickRead => 'Read';

  @override
  String get tickFailed => 'Send failed';

  @override
  String get enterSixDigitCode => 'Please enter the 6-digit verification code.';

  @override
  String get enterYourEmail => 'Please enter your email.';

  @override
  String get enterUniversityEmail => 'Please enter your work email.';

  @override
  String commentsHeader(int count) {
    return 'Comments ($count)';
  }

  @override
  String sayHiTo(String name) {
    return 'Say hi to $name';
  }

  @override
  String removeFromConversation(String name) {
    return 'Remove $name from this conversation?';
  }

  @override
  String removeFromWorkspace(String name) {
    return 'Remove $name from this workspace?';
  }

  @override
  String get linkCopied => 'Link copied to clipboard';

  @override
  String get noUserWithEmail => 'No user found with that email address.';

  @override
  String get searching => 'Searching…';

  @override
  String get replyingToMessage => 'Replying to message';

  @override
  String replyingTo(String name) {
    return 'Replying to $name';
  }

  @override
  String get language => 'Language';

  @override
  String get languageSystem => 'Phone’s language';

  @override
  String get languageSystemCaption => 'Arabic or English, as your phone is set';

  @override
  String get languageEnglish => 'English';

  @override
  String get languageArabic => 'العربية';

  @override
  String get viewProfile => 'View profile';

  @override
  String messagePerson(String name) {
    return 'Message $name';
  }

  @override
  String get openYourChat => 'Open your chat';

  @override
  String get startPrivateChat => 'Start a private chat';

  @override
  String get openingChat => 'Opening chat…';

  @override
  String get couldNotOpenTheChat => 'Could not open the chat. Try again.';

  @override
  String get newDirectChat => 'New direct chat';

  @override
  String get newGroupChat => 'New group';

  @override
  String get directChatCaption => 'Chat one-to-one with someone';

  @override
  String get groupChatCaption => 'Create a group and add people';

  @override
  String get switchToLightMode => 'Switch to light mode';

  @override
  String get switchToDarkMode => 'Switch to dark mode';

  @override
  String get welcomeBackTitle => 'Welcome back';

  @override
  String get signInSubtitle =>
      'Enter your work email. We’ll send you a one-time code, no password needed.';

  @override
  String get deactivatedByMistake => 'Deactivated your account by mistake?';

  @override
  String get verifyEmailTitle => 'Check your email';

  @override
  String get confirmDeletionTitle => 'Confirm account deletion';

  @override
  String get confirmRestoreTitle => 'Confirm account restore';

  @override
  String get restoreAccountTitle => 'Restore your account';

  @override
  String get howSignInWorks => 'How sign-in works';

  @override
  String get signInHelpStep1 => 'Enter your work email address.';

  @override
  String get signInHelpStep2 =>
      'We email you a one-time code. It expires after a few minutes.';

  @override
  String get signInHelpStep3 =>
      'Type the code to sign in. There is no password to remember.';

  @override
  String get signInHelpNoEmail =>
      'No email? Check your spam folder, then use Resend code.';

  @override
  String get gotIt => 'Got it';

  @override
  String get sendMessage => 'Send message';

  @override
  String get recordVoiceMessage => 'Record voice message';

  @override
  String get previousMatch => 'Previous match';

  @override
  String get nextMatch => 'Next match';

  @override
  String get tapToOpen => 'Tap to open';

  @override
  String savedToPath(String path) {
    return 'Saved to $path';
  }

  @override
  String get appearance => 'Appearance';

  @override
  String get appearanceSystem => 'Same as phone';

  @override
  String get appearanceSystemCaption =>
      'Switches with your phone’s light or dark setting';

  @override
  String get appearanceLight => 'Light';

  @override
  String get appearanceDark => 'Dark';

  @override
  String get upNext => 'Up next';

  @override
  String get comingUp => 'Coming up';

  @override
  String get getStartedTitle => 'Start with your first workspace';

  @override
  String get getStartedBody =>
      'A workspace admin can give you a code to join their team. You can also create a workspace for your own team or project.';

  @override
  String get joinWithCode => 'Join with a code';

  @override
  String get createAWorkspace => 'Create a workspace';

  @override
  String get homeAllClearBody =>
      'Nothing is due. New tasks from your workspaces will show up here.';

  @override
  String get addWorkspaceFab => 'Add workspace';

  @override
  String get newChatFab => 'New chat';

  @override
  String get filterUnread => 'Unread';

  @override
  String get filterGroups => 'Groups';

  @override
  String get chatFilters => 'Conversation filters';

  @override
  String get noChatsYetTitle => 'No chats yet';

  @override
  String get noChatsYetBody =>
      'Message a colleague, or start a group for your team.';

  @override
  String get startAChat => 'Start a chat';

  @override
  String get noUnreadChats => 'You’ve read everything';

  @override
  String get clearFilters => 'Show all chats';

  @override
  String get inThisWorkspace => 'In this workspace';

  @override
  String get nothingDueHere => 'Nothing due here right now';

  @override
  String get openTasksSection => 'Open tasks';

  @override
  String get noOpenTasksStaff =>
      'No published tasks are open. Create one from Tasks.';

  @override
  String get didNotReceiveCode => 'Didn\'t receive the code?';

  @override
  String resendCodeIn(String time) {
    return 'Resend code in $time';
  }

  @override
  String get newAnnouncement => 'New announcement';

  @override
  String get inviteCode => 'Invite code';

  @override
  String get sectionOverview => 'Overview';

  @override
  String get workspaceSections => 'Workspace sections';

  @override
  String get peopleSection => 'People';

  @override
  String get seeEveryone => 'See everyone';

  @override
  String get instructorsSection => 'Managers';

  @override
  String get studentsSection => 'Members';

  @override
  String get searchMembers => 'Search by name or username';

  @override
  String noMembersMatch(String query) {
    return 'No one matches “$query”';
  }

  @override
  String membersTotal(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count members',
      one: '1 member',
    );
    return '$_temp0';
  }

  @override
  String get viewAll => 'View all';

  @override
  String get noAnnouncementsHere =>
      'No announcements yet. Updates from your managers will show here.';

  @override
  String get noAnnouncementsHereStaff =>
      'Nothing posted yet. Post the first update for your team.';

  @override
  String postedBy(String name, String time) {
    return '$name · $time';
  }

  @override
  String andMoreStudents(int count) {
    return '+$count';
  }

  @override
  String get noStudentsYet =>
      'No members yet. Share the invite code to bring them in.';

  @override
  String get openWorkspace => 'Open';

  @override
  String openWorkspaceNamed(String name) {
    return 'Open $name';
  }

  @override
  String get teachingRole => 'Managing';

  @override
  String get searchWorkspaces => 'Search workspaces';

  @override
  String latestPrefix(String title) {
    return 'Latest: $title';
  }

  @override
  String noWorkspaceMatches(String query) {
    return 'No workspace matches “$query”';
  }

  @override
  String get peopleFromWorkspaces => 'People from your workspaces';

  @override
  String get searchResultsTitle => 'Results';

  @override
  String get newGroupRowSubtitle => 'Pick two or more people';

  @override
  String get groupNameLabel => 'Group name';

  @override
  String get addDescription => 'Add a description';

  @override
  String get pickAtLeastTwo => 'Pick at least 2 people';

  @override
  String createGroupCount(int count) {
    return 'Create group · $count';
  }

  @override
  String showMoreCount(int count) {
    return 'Show more ($count)';
  }

  @override
  String get selectExactlyOneMember =>
      'Select exactly one person for a direct chat.';

  @override
  String get selectAtLeastTwoMembers =>
      'Select at least two people for a group.';

  @override
  String removeFromSelection(String name) {
    return 'Remove $name';
  }

  @override
  String groupCreated(String name) {
    return 'Group “$name” created';
  }

  @override
  String get noPeopleYet =>
      'Search by name to find someone, or join a workspace to see your teammates here.';

  @override
  String get addPeopleTitle => 'Add people';

  @override
  String addPeopleCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Add $count people',
      one: 'Add 1 person',
    );
    return '$_temp0';
  }

  @override
  String get alreadyInGroup => 'Already in the group';

  @override
  String peopleAdded(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count people added',
      one: '1 person added',
    );
    return '$_temp0';
  }

  @override
  String personAdded(String name) {
    return '$name added';
  }

  @override
  String serverDidNotAdd(String name) {
    return 'The server did not add $name.';
  }

  @override
  String get peopleInChats => 'People';

  @override
  String get messageAction => 'Message';

  @override
  String get editGroup => 'Edit group';

  @override
  String get mediaAndFiles => 'Media & files';

  @override
  String groupMembersCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count members',
      one: '1 member',
    );
    return 'Group · $_temp0';
  }

  @override
  String get searchInMembers => 'Search members';

  @override
  String get noDescriptionYet => 'No description';

  @override
  String noUsersFoundFor(String query) {
    return 'No users found for \"$query\".\nThey may not have an account yet, or may hide themselves from search.';
  }

  @override
  String get tapPeopleToAdd =>
      'Tap people to add them. Search finds anyone by username or email.';

  @override
  String roleChangedTo(String name, String role) {
    return '$name is now $role';
  }

  @override
  String get groupUpdated => 'Group updated';

  @override
  String memberActionsFor(String name) {
    return 'Actions for $name';
  }

  @override
  String get selectAConversation => 'Pick a conversation';

  @override
  String get selectAConversationBody =>
      'Choose a chat on the left, or start a new one.';

  @override
  String get previewPhoto => 'Photo';

  @override
  String get previewVoiceMessage => 'Voice message';

  @override
  String get typingIndicator => 'typing…';

  @override
  String userIsTyping(String name) {
    return '$name is typing…';
  }

  @override
  String peopleAreTyping(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count people are typing…',
      one: '1 person is typing…',
    );
    return '$_temp0';
  }

  @override
  String get forwardAction => 'Forward';

  @override
  String get forwardedLabel => 'Forwarded';

  @override
  String get forwardToTitle => 'Forward to…';

  @override
  String get forwardSearchChats => 'Search chats';

  @override
  String get forwardNoChats => 'No chats to forward to yet.';

  @override
  String get forwardNoMatches => 'No chats match your search.';

  @override
  String forwardSelectedCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count chats selected',
      one: '1 chat selected',
    );
    return '$_temp0';
  }

  @override
  String forwardLimitReached(int max) {
    return 'You can forward to up to $max chats at once.';
  }

  @override
  String forwardedToChats(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Forwarded to $count chats',
      one: 'Forwarded',
    );
    return '$_temp0';
  }

  @override
  String forwardSomeFailed(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count messages couldn’t be forwarded.',
      one: '1 message couldn’t be forwarded.',
    );
    return '$_temp0';
  }

  @override
  String get forwardUnavailable => 'Only sent messages can be forwarded.';

  @override
  String get reactAction => 'React';

  @override
  String get moreReactions => 'More emojis';

  @override
  String get reactionsTitle => 'Reactions';

  @override
  String get reactionTapToRemove => 'Tap to remove';

  @override
  String get editingMessage => 'Editing message';

  @override
  String get cancelEdit => 'Cancel editing';

  @override
  String get saveEdit => 'Save changes';

  @override
  String get editedLabel => 'Edited';

  @override
  String get editFailed => 'Your edit couldn’t be saved.';

  @override
  String get editOffline =>
      'You’re offline. Try editing again when you’re connected.';

  @override
  String get messageTooLong =>
      'This message is too long. Shorten it or send it in parts.';

  @override
  String get reactionFailed => 'Your reaction couldn’t be saved.';

  @override
  String get reactionOffline =>
      'You’re offline. Try reacting again when you’re connected.';

  @override
  String reactionChipLabel(String emoji, int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count reactions',
      one: '1 reaction',
    );
    return '$emoji $_temp0';
  }

  @override
  String reactedWith(String emoji) {
    return 'Reacted with $emoji';
  }

  @override
  String get forwardRecentChats => 'Recent chats';

  @override
  String forwardingMessages(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Forwarding $count messages',
      one: 'Forwarding 1 message',
    );
    return '$_temp0';
  }

  @override
  String reactionsCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count reactions',
      one: '1 reaction',
    );
    return '$_temp0';
  }

  @override
  String get reactionsAll => 'All';

  @override
  String selectAllCount(int count) {
    return 'Select all ($count)';
  }

  @override
  String get deselectAll => 'Deselect all';

  @override
  String get showMessagePreviews => 'Show message previews';

  @override
  String get showMessagePreviewsHelp =>
      'Show the sender and a short message excerpt in push notifications on this device. These may appear on your lock screen.';

  @override
  String get messagePreviewsSaveFailed =>
      'Couldn\'t save this setting. Your previous choice is still on.';

  @override
  String get play => 'Play';

  @override
  String get pause => 'Pause';

  @override
  String get savedToGallery => 'Saved to your gallery';

  @override
  String get savedToDownloads => 'Saved to Downloads';

  @override
  String get allowPhotosToSave => 'Allow photo access in Settings to save';

  @override
  String get couldNotSaveMedia => 'Couldn\'t save it. Try again.';

  @override
  String get saveToPhone => 'Save';

  @override
  String get openWith => 'Open with…';

  @override
  String mediaPosition(int current, int total) {
    return '$current of $total';
  }

  @override
  String get addText => 'Add text';

  @override
  String get editText => 'Edit text';

  @override
  String get typeSomething => 'Type something';

  @override
  String get undo => 'Undo';

  @override
  String get cropAndRotate => 'Crop and rotate';

  @override
  String get draw => 'Draw';

  @override
  String get cropFree => 'Free';

  @override
  String get cropSquare => 'Square';

  @override
  String get rotate => 'Rotate';

  @override
  String get penSize => 'Pen size';

  @override
  String get editPhotoHint => 'Crop, draw or add text, then send';

  @override
  String get couldNotSaveEdits => 'Couldn\'t apply the edits. Try again.';

  @override
  String get shareMedia => 'Share';

  @override
  String get forwardMedia => 'Forward';

  @override
  String get editAndSendPhoto => 'Edit and send';

  @override
  String get moreMediaOptions => 'More';

  @override
  String get messageInfo => 'Message info';

  @override
  String get messageInfoReadBy => 'Read by';

  @override
  String get messageInfoDeliveredTo => 'Delivered to';

  @override
  String messageInfoRemaining(int count) {
    return 'Remaining $count';
  }

  @override
  String get messageInfoRead => 'Read';

  @override
  String get messageInfoDelivered => 'Delivered';

  @override
  String get messageInfoYesterday => 'Yesterday';

  @override
  String get messageInfoEveryoneRead => 'Everyone has read it';

  @override
  String get messageInfoReceiptsOff =>
      'Your read receipts are off, so you can\'t see who read your messages.';

  @override
  String get messageInfoWaiting => 'Not yet';

  @override
  String unreadMessagesDivider(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count unread messages',
      one: '1 unread message',
    );
    return '$_temp0';
  }

  @override
  String get couldNotShareMedia => 'Couldn\'t open sharing. Try again.';

  @override
  String submittedAndReviewed(String score) {
    return 'Submitted — reviewed, score $score.';
  }

  @override
  String scoreValue(String score) {
    return 'Score: $score';
  }

  @override
  String reviewedWithScore(String score) {
    return 'Reviewed — $score';
  }

  @override
  String reviewPerson(String name) {
    return 'Review $name';
  }

  @override
  String reviewedOn(String date) {
    return 'Reviewed $date';
  }

  @override
  String enterAValidScoreFrom(String max) {
    return 'Enter a valid score from 0 to $max.';
  }

  @override
  String get sentBackUpdateBelow =>
      'Sent back for changes. Update your work below.';

  @override
  String get searchWorkspacesHint => 'Search by workspace name or manager';

  @override
  String get chooseNewPhoto => 'Choose a new photo';

  @override
  String get removePhoto => 'Remove photo';

  @override
  String get removeProfilePhotoQuestion => 'Remove your profile photo?';

  @override
  String get removeProfilePhotoMessage =>
      'People will see your initials instead. You can add a photo again at any time.';

  @override
  String get profilePhotoRemoved => 'Profile photo removed.';

  @override
  String get couldNotRemoveThePhoto =>
      'Couldn\'t remove the photo. Check your connection and try again.';

  @override
  String get tapThePhotoToChangeOrRemoveIt =>
      'Tap the photo to change or remove it';

  @override
  String get subTabNotYet => 'Not yet';

  @override
  String get subTabNotYetChip => 'Not handed in yet';

  @override
  String get subNotYetHint =>
      'The deadline hasn\'t passed: these members can still hand in. They count as missing only after it.';

  @override
  String get addMemberSearchLabel => 'Name, username or email';

  @override
  String get addMemberSearchHint => 'e.g. Sara, @sara or sara@company.com';

  @override
  String get addMemberQueryTooShort => 'Type at least 2 characters.';

  @override
  String noUserMatches(String query) {
    return 'No one found for “$query”. Check the spelling; people who turned off being found by username don\'t appear.';
  }

  @override
  String everyoneFoundIsMember(String query) {
    return 'Everyone found for “$query” is already in this workspace.';
  }

  @override
  String candidatesMatch(int count, String query) {
    return '$count people match “$query”. Pick who to add:';
  }

  @override
  String get searchingPeople => 'Searching…';

  @override
  String get addMemberPickHint => 'Tap a person to choose them, then Add.';

  @override
  String keptFirstN(int max) {
    return 'Up to $max at a time: the first $max were kept.';
  }

  @override
  String get editThisPhoto => 'Edit photo';

  @override
  String reviewCountOf(int index, int count) {
    return '$index of $count';
  }

  @override
  String sendNCount(int count) {
    return 'Send $count';
  }

  @override
  String get videoCannotBeEdited => 'Videos are sent as they are.';

  @override
  String get addACaption => 'Add a caption…';

  @override
  String get cropOriginal => 'Original';

  @override
  String get slideToCancel => 'Slide to cancel';

  @override
  String get holdToRecord => 'Hold to record, release to send';

  @override
  String get slideUpToLock => 'Slide up to lock';

  @override
  String albumPhotos(int count) {
    return '$count photos';
  }

  @override
  String twoAreTyping(String first, String second) {
    return '$first and $second are typing…';
  }

  @override
  String manyAreTyping(String first, String second, int others) {
    return '$first, $second and $others more are typing…';
  }

  @override
  String get someoneIsTyping => 'Someone is typing';

  @override
  String get noLongerInWorkspace => 'You’re no longer in this workspace.';

  @override
  String get someDeadlinesDidNotLoad =>
      'Some workspaces’ tasks couldn’t load, so this list may be incomplete. Pull down to try again.';

  @override
  String get untitledTask => 'Untitled task';

  @override
  String get announcementFallback => 'Announcement';

  @override
  String get couldNotLoadWorkspaces => 'Could not load workspaces.';

  @override
  String get couldNotLoadHome => 'Could not load Home.';

  @override
  String get coverImageTypes => 'Choose a JPEG, PNG, GIF or WebP image.';

  @override
  String get coverImageTooLarge => 'Cover images must be 50 MB or smaller.';

  @override
  String offlineSavedWhen(String when) {
    return 'Offline · showing what was saved $when';
  }

  @override
  String get mediaAutoDownload => 'Media auto-download';

  @override
  String get mediaAutoDownloadSubtitle => 'Photos, audio, videos and files';

  @override
  String get whenUsingMobileData => 'When using mobile data';

  @override
  String get whenOnWifi => 'When connected on Wi-Fi';

  @override
  String get autoDownloadPhotos => 'Photos';

  @override
  String get autoDownloadAudio => 'Audio';

  @override
  String get autoDownloadVideos => 'Videos';

  @override
  String get autoDownloadDocuments => 'Documents';

  @override
  String get voiceMessagesAlwaysDownload =>
      'Voice messages are always downloaded so they play right away. Anything else waits for a tap.';

  @override
  String tapToDownloadSize(String size) {
    return 'Tap to download · $size';
  }

  @override
  String get tapToDownload => 'Tap to download';

  @override
  String tomorrowAt(String time) {
    return 'Tomorrow · $time';
  }

  @override
  String yesterdayAt(String time) {
    return 'Yesterday · $time';
  }

  @override
  String get taskGroupOverdue => 'Overdue';

  @override
  String get taskGroupNext7Days => 'Next 7 days';

  @override
  String get taskGroupLater => 'Later';

  @override
  String get taskGroupNoDueDate => 'No due date';

  @override
  String get taskGroupDone => 'Done';

  @override
  String submittedWhen(String time) {
    return 'Submitted $time';
  }

  @override
  String downloadNamed(String name) {
    return 'Download $name';
  }

  @override
  String newFileSize(String size) {
    return 'New · $size';
  }

  @override
  String get readReceiptsBody =>
      'Let others see when you\'ve read their messages.';

  @override
  String get chatThemeMaroon => 'Maroon';

  @override
  String get chatThemeBerry => 'Berry';

  @override
  String get chatThemeOcean => 'Ocean';

  @override
  String get chatThemeSunset => 'Sunset';

  @override
  String get chatThemeMint => 'Mint';

  @override
  String get chatThemeGrape => 'Grape';

  @override
  String get chatThemeLagoon => 'Lagoon';

  @override
  String get chatThemeHoney => 'Honey';

  @override
  String get chatThemeSlate => 'Slate';

  @override
  String get chatThemeMagenta => 'Magenta';

  @override
  String chatBubbleColorIs(String name) {
    return 'Chat bubble color, $name';
  }

  @override
  String chatThemeOption(String name) {
    return '$name theme';
  }

  @override
  String captionColorNumber(int number) {
    return 'Caption color $number';
  }

  @override
  String verificationDigitLabel(int index, int count) {
    return 'Verification code digit $index of $count';
  }

  @override
  String get notShared => 'Not shared';

  @override
  String noWorkspacesFoundFor(String query) {
    return 'No workspaces found for \"$query\"';
  }

  @override
  String get messageInstructor => 'Message the instructor';

  @override
  String get lockedNextStep =>
      'Need more time? Ask the instructor; they can reopen it or allow a late submission.';

  @override
  String get instructor => 'Instructor';

  @override
  String dueOnPassed(String date) {
    return 'Due $date (passed)';
  }

  @override
  String taskPublishedWhen(String date) {
    return 'Task published $date';
  }

  @override
  String get seeWhoHasntSubmitted => 'See who hasn’t submitted';

  @override
  String get youCanResubmitBeforeDeadline =>
      'You can resubmit or update your work before the deadline.';

  @override
  String get uploadingEllipsis => 'Uploading…';

  @override
  String submissionsCount(int count) {
    return 'Submissions ($count)';
  }

  @override
  String couldNotReadNamed(String name) {
    return 'Could not read $name.';
  }

  @override
  String get roleOwner => 'Owner';

  @override
  String get starterHi => '👋 Hi!';

  @override
  String get starterNotes => 'Can you share the notes?';

  @override
  String get starterDeadline => 'When is the deadline?';

  @override
  String get starterDone => 'Done ✓';

  @override
  String get chatFileEmpty => 'The file is empty.';

  @override
  String get chatFileOverLimit => 'Files larger than 1 GB can’t be sent.';

  @override
  String get chatFileTypeNotSupported =>
      'This type of file is not supported in chat.';

  @override
  String get chatAttachmentNotSentYet =>
      'This attachment hasn’t been sent yet.';

  @override
  String get chatCouldNotAddMembers => 'Could not add members.';

  @override
  String get chatDeleting => 'Deleting…';

  @override
  String get chatDraftLabel => 'Draft:';

  @override
  String get chatConnecting => 'Connecting…';

  @override
  String get chatWaitingForNetwork => 'Waiting for network…';

  @override
  String get swipePin => 'Pin';

  @override
  String get swipeUnpin => 'Unpin';

  @override
  String get swipeRead => 'Read';

  @override
  String get swipeUnread => 'Unread';

  @override
  String get chatPin => 'Pin chat';

  @override
  String get chatUnpin => 'Unpin chat';

  @override
  String get chatMarkRead => 'Mark as read';

  @override
  String get chatMarkUnread => 'Mark as unread';

  @override
  String get chatMarkedUnread => 'Marked as unread';

  @override
  String get chatTextCopied => 'Copied';

  @override
  String messageInfoBefore(String time) {
    return 'Before $time';
  }

  @override
  String get messageInfoTimeUnknown => 'Time unavailable';

  @override
  String messageInfoPeerMayHide(String name) {
    return 'If $name has read receipts off, this stays \"Not yet\" even after they read it.';
  }

  @override
  String get replyingToYou => 'Replying to yourself';

  @override
  String sentBy(String name) {
    return 'Sent by $name';
  }

  @override
  String get sentByYou => 'Sent by you';

  @override
  String get mediaTabMedia => 'Media';

  @override
  String get mediaTabDocs => 'Docs';

  @override
  String get mediaTabLinks => 'Links';

  @override
  String get noMatchingMedia => 'No matching media';

  @override
  String get noMediaSharedYet => 'No media shared yet';

  @override
  String get noMatchingStickers => 'No matching stickers';

  @override
  String get noStickersSharedYet => 'No stickers shared yet';

  @override
  String get thisMonth => 'This month';

  @override
  String memberRemoved(String name) {
    return '$name removed.';
  }

  @override
  String get infoSearch => 'Search';

  @override
  String get infoPin => 'Pin';

  @override
  String get infoUnpin => 'Unpin';

  @override
  String get showKeyboard => 'Keyboard';

  @override
  String get stickersAndEmoji => 'Stickers and emoji';

  @override
  String get emojiTab => 'Emoji';

  @override
  String get emojiRecent => 'Recently used';

  @override
  String get emojiSmileys => 'Smileys';

  @override
  String get emojiPeople => 'People';

  @override
  String get emojiNature => 'Nature';

  @override
  String get emojiFood => 'Food';

  @override
  String get emojiActivities => 'Activities';

  @override
  String get emojiTravel => 'Travel';

  @override
  String get emojiObjects => 'Objects';

  @override
  String get emojiSymbols => 'Symbols';

  @override
  String get emojiBackspace => 'Delete the last character';

  @override
  String get textFormatting => 'Text formatting';

  @override
  String get closeTextFormatting => 'Close text formatting';

  @override
  String get formatBold => 'Bold';

  @override
  String get formatItalic => 'Italic';

  @override
  String get formatUnderline => 'Underline';

  @override
  String get formatStrikethrough => 'Strikethrough';

  @override
  String get formatCode => 'Code';

  @override
  String get formatCodeBlock => 'Code block';

  @override
  String get formatBulletedList => 'Bulleted list';

  @override
  String get formatNumberedList => 'Numbered list';

  @override
  String get formatQuote => 'Quote';
}
