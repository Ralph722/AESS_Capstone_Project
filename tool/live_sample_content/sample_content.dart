import 'package:alumni_system/core/constants/event_category_constants.dart';
import 'package:alumni_system/features/surveys/models/survey_model.dart';

/// Shared titles / payloads for the live draft sample seed.
/// Keep the `[Sample]` prefix so admins can find and delete these later.

const sampleTitlePrefix = '[Sample]';

const surveyTitleAllTypes = '$sampleTitlePrefix Alumni feedback — all question types';
const surveyTitleHomecoming = '$sampleTitlePrefix Homecoming interest check';
const surveyTitleMentorship = '$sampleTitlePrefix Mentorship preference poll';

const eventThemeBatch2024 = '$sampleTitlePrefix Batch 2024 reunion mixer';
const eventThemeCareerFair = '$sampleTitlePrefix Career fair — all alumni';
const eventThemeWebinar = '$sampleTitlePrefix Alumni webinar — career tips';

const jobTitleJuniorDev = '$sampleTitlePrefix Junior software developer';
const jobTitleItSupport = '$sampleTitlePrefix IT support associate';
const jobTitleAdminAssistant = '$sampleTitlePrefix Administrative assistant';

const targetedEventBatchYear = '2024';

List<String> get allSampleSurveyTitles => const [
      surveyTitleAllTypes,
      surveyTitleHomecoming,
      surveyTitleMentorship,
    ];

List<String> get allSampleEventThemes => const [
      eventThemeBatch2024,
      eventThemeCareerFair,
      eventThemeWebinar,
    ];

List<String> get allSampleJobTitles => const [
      jobTitleJuniorDev,
      jobTitleItSupport,
      jobTitleAdminAssistant,
    ];

class SampleSurveySpec {
  const SampleSurveySpec({
    required this.title,
    required this.description,
    required this.questions,
  });

  final String title;
  final String description;
  final List<SampleQuestionSpec> questions;
}

class SampleQuestionSpec {
  const SampleQuestionSpec({
    required this.type,
    required this.prompt,
    this.required = true,
    this.options = const [],
    this.scaleMin,
    this.scaleMax,
  });

  final SurveyQuestionType type;
  final String prompt;
  final bool required;
  final List<String> options;
  final int? scaleMin;
  final int? scaleMax;
}

class SampleEventSpec {
  const SampleEventSpec({
    required this.theme,
    required this.venue,
    required this.description,
    required this.category,
    required this.targetBatchYears,
    required this.daysFromNow,
    this.startTime = '09:00',
    this.endTime = '17:00',
  });

  final String theme;
  final String venue;
  final String description;
  final String category;
  final List<String> targetBatchYears;
  final int daysFromNow;
  final String startTime;
  final String endTime;
}

class SampleJobSpec {
  const SampleJobSpec({
    required this.jobTitle,
    required this.companyName,
    required this.location,
    required this.description,
    required this.targetPrograms,
    required this.jobType,
    required this.experienceLevel,
    this.isRemote = false,
    this.salaryRange = '',
    this.requirements = const [],
    this.benefits = const [],
  });

  final String jobTitle;
  final String companyName;
  final String location;
  final String description;
  final List<String> targetPrograms;
  final String jobType;
  final String experienceLevel;
  final bool isRemote;
  final String salaryRange;
  final List<String> requirements;
  final List<String> benefits;
}

List<SampleSurveySpec> get sampleSurveys => const [
      SampleSurveySpec(
        title: surveyTitleAllTypes,
        description:
            'Draft sample covering every classic question type. Safe to publish later after review.',
        questions: [
          SampleQuestionSpec(
            type: SurveyQuestionType.text,
            prompt: 'What is your current job title (or “student / seeking”)?',
          ),
          SampleQuestionSpec(
            type: SurveyQuestionType.longText,
            prompt: 'What support from the alumni office would help you most?',
          ),
          SampleQuestionSpec(
            type: SurveyQuestionType.singleChoice,
            prompt: 'How connected do you feel to USTP Oroquieta alumni?',
            options: ['Very connected', 'Somewhat', 'Not much', 'Not at all'],
          ),
          SampleQuestionSpec(
            type: SurveyQuestionType.multipleChoice,
            prompt: 'Which topics interest you? (select all that apply)',
            options: [
              'Job leads',
              'Mentorship',
              'Events',
              'Further studies',
              'Volunteering',
            ],
          ),
          SampleQuestionSpec(
            type: SurveyQuestionType.scale,
            prompt: 'Rate the usefulness of alumni communications (1–5).',
            scaleMin: 1,
            scaleMax: 5,
          ),
          SampleQuestionSpec(
            type: SurveyQuestionType.date,
            prompt: 'When did you last attend an alumni activity? (approx.)',
            required: false,
          ),
        ],
      ),
      SampleSurveySpec(
        title: surveyTitleHomecoming,
        description: 'Short draft to gauge homecoming interest.',
        questions: [
          SampleQuestionSpec(
            type: SurveyQuestionType.singleChoice,
            prompt: 'Would you attend a homecoming this year?',
            options: ['Yes', 'Maybe', 'No'],
          ),
          SampleQuestionSpec(
            type: SurveyQuestionType.text,
            prompt: 'Any comments or preferred dates?',
            required: false,
          ),
        ],
      ),
      SampleSurveySpec(
        title: surveyTitleMentorship,
        description: 'Draft poll on mentorship preferences.',
        questions: [
          SampleQuestionSpec(
            type: SurveyQuestionType.multipleChoice,
            prompt: 'How would you like to engage with mentorship?',
            options: [
              'Be a mentor',
              'Find a mentor',
              'Join a group session',
              'Not interested right now',
            ],
          ),
          SampleQuestionSpec(
            type: SurveyQuestionType.scale,
            prompt: 'How important is mentorship to you right now? (1–5)',
            scaleMin: 1,
            scaleMax: 5,
          ),
        ],
      ),
    ];

List<SampleEventSpec> get sampleEvents => const [
      SampleEventSpec(
        theme: eventThemeBatch2024,
        venue: 'USTP Oroquieta Campus',
        description:
            'Casual reunion mixer for Batch 2024. Cover photo to be added before publish.',
        category: EventCategoryConstants.homecoming,
        targetBatchYears: [targetedEventBatchYear],
        daysFromNow: 45,
        startTime: '14:00',
        endTime: '18:00',
      ),
      SampleEventSpec(
        theme: eventThemeCareerFair,
        venue: 'USTP Oroquieta Multi-purpose Hall',
        description:
            'Open career fair for all alumni. Employers and alumni booths.',
        category: EventCategoryConstants.career,
        targetBatchYears: [],
        daysFromNow: 60,
        startTime: '08:30',
        endTime: '16:00',
      ),
      SampleEventSpec(
        theme: eventThemeWebinar,
        venue: 'Online (Zoom link TBA)',
        description:
            'Webinar on resume tips and interview readiness for all alumni.',
        category: EventCategoryConstants.seminar,
        targetBatchYears: [],
        daysFromNow: 30,
        startTime: '19:00',
        endTime: '20:30',
      ),
    ];

List<SampleJobSpec> get sampleJobs => const [
      SampleJobSpec(
        jobTitle: jobTitleJuniorDev,
        companyName: 'Sample Tech Partners',
        location: 'Cagayan de Oro / Hybrid',
        description:
            'Entry-level developer role for BSIT alumni. Draft only — add cover before publishing.',
        targetPrograms: ['BSIT'],
        jobType: 'Full-time',
        experienceLevel: 'Entry level',
        isRemote: false,
        salaryRange: 'PHP 20,000 – 28,000',
        requirements: [
          'BSIT or related degree',
          'Basic web or mobile development',
          'Willingness to learn',
        ],
        benefits: ['HMO eligibility', 'Training support'],
      ),
      SampleJobSpec(
        jobTitle: jobTitleItSupport,
        companyName: 'Sample Campus Services Co.',
        location: 'Misamis Occidental',
        description:
            'IT support associate recommended for BSIT graduates. Draft sample posting.',
        targetPrograms: ['BSIT'],
        jobType: 'Full-time',
        experienceLevel: 'Entry level',
        salaryRange: 'PHP 18,000 – 24,000',
        requirements: [
          'Troubleshooting hardware/software',
          'Customer-facing communication',
        ],
        benefits: ['Night differential when applicable'],
      ),
      SampleJobSpec(
        jobTitle: jobTitleAdminAssistant,
        companyName: 'Sample Civic Office',
        location: 'Oroquieta City',
        description:
            'Administrative assistant open to all programs. Draft sample posting.',
        targetPrograms: [],
        jobType: 'Full-time',
        experienceLevel: 'Entry level',
        salaryRange: 'PHP 15,000 – 20,000',
        requirements: [
          'Office productivity tools',
          'Organized and professional',
        ],
        benefits: ['Government holidays'],
      ),
    ];
