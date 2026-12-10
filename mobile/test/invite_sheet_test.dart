import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:music_room/core/members_service.dart';
import 'package:music_room/core/realtime_service.dart';
import 'package:music_room/data/models/friend.dart';
import 'package:music_room/friends/friends_service.dart';
import 'package:music_room/ui/screens/room/invite_sheet.dart';

const bob = UserSummary(userId: 'u1', displayName: 'Bob');
const chloe = UserSummary(userId: 'u2', displayName: 'Chloe');
const david = UserSummary(userId: 'u3', displayName: 'David');

// Fakes: answer from memory and record the actions
class FakeMembersService implements MembersService {
  final invited = <UserSummary>[];
  final actions = <String>[];
  MembersFailure? failure;

  @override
  Future<List<UserSummary>> members(String roomId) async => List.of(invited);

  @override
  Future<void> invite(String roomId, String userId) async {
    if (failure != null) throw failure!;
    actions.add('invite $roomId $userId');
    if (!invited.any((u) => u.userId == userId)) {
      invited.add([bob, chloe, david].firstWhere((u) => u.userId == userId));
    }
  }

  @override
  Future<void> remove(String roomId, String userId) async {
    actions.add('remove $roomId $userId');
    invited.removeWhere((u) => u.userId == userId);
  }
}

class FakeFriendsService implements FriendsService {
  final searches = <String>[];
  // David is not a friend: only the search finds him
  List<SearchResult> searchResults = const [
    SearchResult(user: david, friendship: Friendship.none),
    SearchResult(user: bob, friendship: Friendship.accepted),
  ];

  @override
  Future<List<UserSummary>> list() async => [bob, chloe];

  @override
  Future<List<SearchResult>> search(String query) async {
    searches.add(query);
    return List.of(searchResults);
  }

  @override
  noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late FakeMembersService members;
  late FakeFriendsService friends;
  late StreamController<RealtimeEvent> events;

  setUp(() {
    members = FakeMembersService();
    friends = FakeFriendsService();
    events = StreamController<RealtimeEvent>.broadcast();
    addTearDown(events.close);
  });

  Future<void> open(WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => showInviteSheet(
                context,
                roomId: 'r1',
                members: members,
                friends: friends,
                events: events.stream,
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  Finder inviteButton(String name) => find.descendant(
    of: find.widgetWithText(ListTile, name),
    matching: find.widgetWithText(TextButton, 'Invite'),
  );

  Future<void> searchFor(WidgetTester tester, String text) async {
    await tester.enterText(find.byType(TextField), text);
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
  }

  testWidgets('shows the invited people and suggests my friends', (
    tester,
  ) async {
    members.invited.add(bob);
    await open(tester);

    expect(find.text('Invited - 1'), findsOneWidget);
    expect(find.text('Your friends'), findsOneWidget);
    expect(inviteButton('Chloe'), findsOneWidget);
  });

  testWidgets('an invited friend is not suggested again', (tester) async {
    members.invited.add(bob);
    await open(tester);

    expect(find.text('Bob'), findsOneWidget); // only in the invited list
    expect(inviteButton('Bob'), findsNothing);
  });

  testWidgets('nobody invited yet is said', (tester) async {
    await open(tester);

    expect(find.text('Invited - 0'), findsOneWidget);
    expect(find.text('Nobody invited yet.'), findsOneWidget);
  });

  testWidgets('inviting a friend moves them to the invited list', (
    tester,
  ) async {
    await open(tester);

    await tester.tap(inviteButton('Chloe'));
    await tester.pumpAndSettle();

    expect(members.actions, ['invite r1 u2']);
    expect(find.text('Invited - 1'), findsOneWidget);
    expect(inviteButton('Chloe'), findsNothing);
  });

  testWidgets('removing an invited person offers them again', (tester) async {
    members.invited.add(chloe);
    await open(tester);
    expect(inviteButton('Chloe'), findsNothing);

    await tester.tap(find.byTooltip('Remove'));
    await tester.pumpAndSettle();

    expect(members.actions, ['remove r1 u2']);
    expect(find.text('Invited - 0'), findsOneWidget);
    expect(inviteButton('Chloe'), findsOneWidget);
  });

  testWidgets('anyone can be found by name and invited, friend or not', (
    tester,
  ) async {
    await open(tester);

    await searchFor(tester, 'Da');

    expect(friends.searches, ['Da']);
    expect(find.text('Results'), findsOneWidget);
    expect(find.text('Your friends'), findsNothing);
    expect(find.text('Chloe'), findsNothing); // the friends list gives way
    await tester.tap(inviteButton('David'));
    await tester.pumpAndSettle();
    expect(members.actions, ['invite r1 u3']);
  });

  testWidgets('a person already invited is not in the results', (tester) async {
    members.invited.add(bob);
    await open(tester);

    await searchFor(tester, 'Bo');

    expect(find.text('Bob'), findsOneWidget); // once, in the invited list
    expect(inviteButton('Bob'), findsNothing);
  });

  testWidgets('the search waits for a pause in typing', (tester) async {
    await open(tester);

    await tester.enterText(find.byType(TextField), 'D');
    await tester.enterText(find.byType(TextField), 'Da');
    await tester.pump();
    expect(find.byType(LinearProgressIndicator), findsOneWidget);
    expect(friends.searches, isEmpty);
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();

    expect(friends.searches, ['Da']); // one call for two keystrokes
  });

  testWidgets('erasing the text brings the friends back', (tester) async {
    await open(tester);
    await searchFor(tester, 'Da');

    await tester.enterText(find.byType(TextField), '');
    await tester.pumpAndSettle();

    expect(find.text('Your friends'), findsOneWidget);
    expect(inviteButton('Chloe'), findsOneWidget);
  });

  testWidgets('a search without answer says so', (tester) async {
    friends.searchResults = const [];
    await open(tester);

    await searchFor(tester, 'Zz');

    expect(find.text('No one found'), findsOneWidget);
  });

  testWidgets('a refused invitation shows the reason', (tester) async {
    members.failure = const MembersFailure(
      'user_not_found',
      'This user no longer exists.',
    );
    await open(tester);

    await tester.tap(inviteButton('Chloe'));
    await tester.pumpAndSettle();

    expect(find.text('This user no longer exists.'), findsOneWidget);
    expect(find.text('Invited - 0'), findsOneWidget);
  });

  testWidgets('room.changed of this room refreshes the invited list', (
    tester,
  ) async {
    await open(tester);

    members.invited.add(chloe); // invited from another device
    events.add(RealtimeEvent(event: 'room.changed', roomId: 'r1'));
    await tester.pumpAndSettle();

    expect(find.text('Invited - 1'), findsOneWidget);
  });

  testWidgets('room.changed of another room is ignored', (tester) async {
    await open(tester);

    members.invited.add(chloe);
    events.add(RealtimeEvent(event: 'room.changed', roomId: 'other'));
    await tester.pumpAndSettle();

    expect(find.text('Invited - 0'), findsOneWidget);
  });
}
