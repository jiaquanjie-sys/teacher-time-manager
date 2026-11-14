class NotificationPayload {
  const NotificationPayload({
    required this.title,
    required this.body,
    required this.sourceModule,
    required this.sourceEntityId,
    this.deepLink = '',
  });

  final String title;
  final String body;
  final String sourceModule;
  final String sourceEntityId;
  final String deepLink;

  Map<String, Object?> toJson() => {
        'title': title,
        'body': body,
        'deepLink': deepLink,
        'sourceModule': sourceModule,
        'sourceEntityId': sourceEntityId,
      };

  factory NotificationPayload.fromJson(Map<String, Object?> json) {
    return NotificationPayload(
      title: '${json['title'] ?? ''}',
      body: '${json['body'] ?? ''}',
      deepLink: '${json['deepLink'] ?? ''}',
      sourceModule: '${json['sourceModule'] ?? ''}',
      sourceEntityId: '${json['sourceEntityId'] ?? ''}',
    );
  }
}

class NotificationJob {
  const NotificationJob({
    required this.id,
    required this.ruleId,
    required this.eventType,
    required this.fireAt,
    required this.status,
    required this.payload,
    required this.sentAt,
    required this.createdAt,
  });

  final String id;
  final String? ruleId;
  final String eventType;
  final String fireAt;
  final String status;
  final NotificationPayload payload;
  final String? sentAt;
  final String createdAt;
}

class UpsertNotificationJobInput {
  const UpsertNotificationJobInput({
    required this.id,
    required this.ruleId,
    required this.eventType,
    required this.fireAt,
    required this.payload,
    this.status = 'pending',
  });

  final String id;
  final String ruleId;
  final String eventType;
  final String fireAt;
  final NotificationPayload payload;
  final String status;
}

const classBeforeEvent = 'class_before';
const tutoringBeforeEvent = 'tutoring_before';
const studyBeforeEvent = 'study_before';
const fitnessBeforeEvent = 'fitness_before';

const classBeforeRuleId = 'rule-class-before';
const tutoringBeforeRuleId = 'rule-tutoring-before';
const studyBeforeRuleId = 'rule-study-before';
const fitnessBeforeRuleId = 'rule-fitness-before';

String notificationJobDedupKey({
  required String eventType,
  required String fireAtIso,
  required String sourceEntityId,
}) {
  return '$eventType|$fireAtIso|$sourceEntityId';
}
