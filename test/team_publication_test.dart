import 'package:flutter_test/flutter_test.dart';
import 'package:volleyace/src/sharing/team_publication.dart';

Map<String, dynamic> bundle() => {
      'type': 'team-bundle',
      'formatVersion': 1,
      'team': {
        'id': 1,
        'name': 'Team',
        'players': [
          {'personId': 7}
        ],
        'coaches': []
      },
      'teams': [
        {'id': 1},
        {'id': 2}
      ],
      'people': {
        'people': [
          {'id': 7, 'name': 'Teammitglied'},
          {'id': 8, 'name': 'Fremder Gast'}
        ]
      },
      'matchStats': {
        'matches': [
          {'id': 4, 'teamId': 1}
        ]
      },
      'training': {
        'sessions': [
          {
            'id': 5,
            'teamId': 1,
            'teamIds': [1]
          }
        ]
      },
      'trainingPlans': {'plans': []},
      'trainingExercises': {'exercises': []},
      'settings': {'serverUrl': 'private'},
      'arcade': {'secret': true},
      'tactics': {'board': 'global'},
      'home': {'state': 'private'},
    };

void main() {
  test(
      'cloud package is allowlisted and only contains the selected team and people',
      () {
    final result = TeamPublication.fromBundle(bundle());
    expect(result['type'], 'team-publication');
    expect(result.keys, everyElement(isIn(TeamPublication.allowedKeys)));
    expect(result['teams'], hasLength(1));
    expect(
        publicationRecords(result['people'], 'people')
            .map((item) => item['id']),
        [7]);
    expect(result.containsKey('settings'), isFalse);
    expect(result.containsKey('tactics'), isFalse);
  });
  test('multi-team training is blocked before publishing', () {
    final input = bundle();
    input['training'] = {
      'sessions': [
        {
          'teamId': 1,
          'teamIds': [1, 2]
        }
      ]
    };
    expect(() => TeamPublication.fromBundle(input), throwsFormatException);
  });
  test('ambiguous matches are blocked before publishing', () {
    final input = bundle();
    input['matchStats'] = {
      'matches': [
        {'teamId': 2}
      ]
    };
    expect(() => TeamPublication.fromBundle(input), throwsFormatException);
  });
}
