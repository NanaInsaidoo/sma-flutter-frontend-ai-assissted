import '../../common/public_id.dart';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:file_picker/file_picker.dart';

import '../../theme/app_theme.dart';
import '../data/platform_api_client.dart';
import '../data/platform_repository.dart';
import '../domain/platform_models.dart';
import 'document_opener.dart';

const _schoolDocumentLabels = [
  'Business registration certificate',
  'GES registration document',
  'Social welfare approval',
  'School crest or logo',
  'School front photo',
];

const _requiredSchoolDocumentLabels = <String>{};

enum _SubmissionAction { schools, viewSchool }

class _SubmissionDetail extends StatelessWidget {
  const _SubmissionDetail({required this.label, required this.value});
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Text(
        label,
        style: const TextStyle(
          color: AppColors.muted,
          fontSize: 11,
          fontWeight: FontWeight.w700,
        ),
      ),
      const Spacer(),
      Flexible(
        child: Text(
          value.isEmpty ? 'Not provided' : value,
          textAlign: TextAlign.right,
          style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w900),
        ),
      ),
    ],
  );
}

String _ghanaCountryValue(List<String> countries) {
  for (final country in countries) {
    if (country.trim().toLowerCase() == 'ghana') return country;
  }
  return 'Ghana';
}

bool _isSeniorSecondaryGrade(String value) {
  final normalized = value.trim().toLowerCase().replaceAll(
    RegExp(r'[^a-z0-9]'),
    '',
  );
  return normalized.startsWith('shs') ||
      normalized.contains('seniorhigh') ||
      normalized.contains('seniorsecondary');
}

class SchoolCreationScreen extends StatefulWidget {
  const SchoolCreationScreen({
    super.key,
    required this.accessToken,
    required this.onRefreshAccessToken,
    required this.repository,
    required this.onBack,
    required this.onCreated,
    this.onViewCreated,
    this.onStepSaved,
    this.initialLookups,
    this.lookupLoader,
    this.existingSchool,
    this.initialStep,
    this.singleStepEdit = false,
    this.onStepUpdated,
    this.initialRecord,
    this.initialDocuments,
    this.initialGradeLevels,
  });

  final String? accessToken;
  final Future<String?> Function() onRefreshAccessToken;
  final PlatformRepository repository;
  final VoidCallback onBack;
  final VoidCallback onCreated;
  final ValueChanged<String>? onViewCreated;
  final VoidCallback? onStepSaved;
  final SchoolCreationLookups? initialLookups;
  final Future<SchoolCreationLookups> Function()? lookupLoader;
  final ManagedSchool? existingSchool;
  final int? initialStep;
  final bool singleStepEdit;
  final Future<void> Function()? onStepUpdated;
  final SchoolOnboardingRecord? initialRecord;
  final List<SchoolDocumentInfo>? initialDocuments;
  final List<SchoolGradeLevelInfo>? initialGradeLevels;

  @override
  State<SchoolCreationScreen> createState() => _SchoolCreationScreenState();
}

class _SchoolCreationScreenState extends State<SchoolCreationScreen> {
  final _schoolName = TextEditingController();
  final _motto = TextEditingController();
  final _yearFounded = TextEditingController();
  final _gesCode = TextEditingController();
  final _gesRegistrationDate = TextEditingController();
  final _gesRegistrationTypeOther = TextEditingController();
  final _registrationNumber = TextEditingController();
  final _businessRegistrationDate = TextEditingController();
  final _businessRegistrationTypeOther = TextEditingController();
  final _gemisCode = TextEditingController();
  final _taxIdNumber = TextEditingController();
  final _socialWelfareNumber = TextEditingController();
  final _socialWelfareOfficer = TextEditingController();
  final _socialWelfareDate = TextEditingController();
  final _houseNumber = TextEditingController();
  final _streetName = TextEditingController();
  final _address = TextEditingController();
  final _ghanaPostAddress = TextEditingController();
  final _district = TextEditingController();
  final _gpsLatitude = TextEditingController();
  final _gpsLongitude = TextEditingController();
  final _town = TextEditingController();
  final _phone = TextEditingController();
  final _phoneNetwork = TextEditingController();
  final _secondaryPhone = TextEditingController();
  final _secondaryPhoneNetwork = TextEditingController();
  final _officePhone = TextEditingController();
  final _email = TextEditingController();
  final _website = TextEditingController();
  final _socialMedia = TextEditingController();
  final _administratorName = TextEditingController();
  final _administratorPhone = TextEditingController();
  final _administratorEmail = TextEditingController();

  int _completedSteps = 0;
  String _schoolCategory = '';
  final Set<String> _schoolCategories = {};
  String _educationLevel = '';
  String _gesRegistrationType = '';
  String _businessRegistrationType = '';
  String _socialWelfareStatus = '';
  String _region = '';
  int? _savedRegionId;
  int? _savedDistrictId;
  String _country = 'Ghana';
  String _socialMediaPlatform = '';
  final List<SocialMediaContact> _socialMediaLinks = [];
  final List<SchoolPhoneContact> _phoneContacts = [];
  final Set<String> _levels = {'Kindergarten', 'Primary'};
  final Map<String, int> _gradeStreams = {};
  final Map<String, int> _savedGradeLevelIds = {};
  final Set<String> _customGradeLevels = {};
  String _academicYear = '';
  String _academicTerm = '';
  String _termDescription = '';
  DateTime? _termStartDate;
  DateTime? _termEndDate;
  final List<_CalendarEvent> _events = [];
  final Map<String, PlatformFile> _documents = {};
  String? _customSchoolId;
  late SchoolCreationLookups _lookups =
      (widget.initialLookups ?? SchoolCreationLookups.empty()).copyWith(
        gradeLevels: const [],
        gradeLevelIds: const {},
      );
  bool _loadingLookups = false;
  bool _loadingGradeLevels = false;
  String? _gradeLevelsError;
  bool _loadingDistricts = false;
  bool _loadingCities = false;
  bool _loadingExistingRecord = false;
  String? _existingRecordError;
  int? _wizardStep = 0;

  static const _steps = [
    _SetupStep(
      'School Information',
      'School name, education level, year founded, and motto.',
      Icons.school_outlined,
    ),
    _SetupStep(
      'Registration Details',
      'GES, business registration, and tax identification.',
      Icons.badge_outlined,
    ),
    _SetupStep(
      'Social Welfare',
      'Optional approval and compliance details. These can be added later.',
      Icons.verified_user_outlined,
    ),
    _SetupStep(
      'Address & Location',
      'Physical address, region, town, GPS, and directions.',
      Icons.location_on_outlined,
    ),
    _SetupStep(
      'Contact Information',
      'Phone numbers, email addresses, and school administrator.',
      Icons.contact_phone_outlined,
    ),
    _SetupStep(
      'Supporting Documents',
      'Add registration and compliance documents now or later.',
      Icons.upload_file_outlined,
    ),
    _SetupStep(
      'Create Class Structure',
      'Define levels, classes, streams, and sections.',
      Icons.account_tree_outlined,
    ),
    _SetupStep(
      'Set School Calendar',
      'Configure the academic year, terms, and important dates.',
      Icons.calendar_month_outlined,
    ),
    _SetupStep(
      'Review & Submit',
      'Review all information and complete school onboarding.',
      Icons.task_alt_outlined,
    ),
  ];

  @override
  void initState() {
    super.initState();
    _hydrateExistingSchool();
    final initialRecord = widget.initialRecord;
    if (initialRecord != null) {
      _hydrateFromRecord(initialRecord);
      final documents = widget.initialDocuments;
      if (documents != null) _hydrateDocuments(documents);
      final grades = widget.initialGradeLevels;
      if (grades != null) _hydrateGradeLevels(grades);
      _wizardStep = widget.initialStep ?? _wizardStep;
    } else {
      _loadExistingSchoolRecord();
    }
    if (widget.initialLookups == null) _loadLookups();
    if (_customSchoolId == null) {
      _loadDefaultGradeLevels();
    }
  }

  void _hydrateExistingSchool() {
    final school = widget.existingSchool;
    if (school == null) return;
    _customSchoolId = school.code == 'PENDING' ? null : school.code;
    _schoolName.text = school.name;
    _town.text = school.town == 'Not provided' ? '' : school.town;
    _administratorName.text = school.administratorName == 'Not provided'
        ? ''
        : school.administratorName;
    _administratorPhone.text = school.administratorPhone == 'Not provided'
        ? ''
        : school.administratorPhone;
    _administratorEmail.text = school.administratorEmail == 'Not provided'
        ? ''
        : school.administratorEmail;
    _completedSteps = _stepFromProgress(school.progress);
    _wizardStep = widget.initialStep ?? _completedSteps;
  }

  int _stepFromProgress(double progress) {
    final normalized = progress.isNaN ? 0.0 : progress.clamp(0.0, 1.0);
    final step = (normalized * _steps.length).floor();
    return step.clamp(0, _steps.length - 1);
  }

  Future<void> _loadExistingSchoolRecord() async {
    final customSchoolId = _customSchoolId;
    if (customSchoolId == null || customSchoolId.isEmpty) return;
    setState(() {
      _loadingExistingRecord = true;
      _existingRecordError = null;
    });
    try {
      final record = await widget.repository.getSchoolOnboardingRecord(
        customSchoolId,
      );
      List<SchoolDocumentInfo>? savedDocuments;
      List<SchoolGradeLevelInfo>? savedGradeLevels;
      var gradeLevelsRequestFailed = false;
      try {
        savedDocuments = await widget.repository.getSchoolDocuments(
          customSchoolId,
        );
      } catch (_) {
        // The school record can still hydrate when document listing is
        // temporarily unavailable.
      }
      try {
        savedGradeLevels = await widget.repository.getSchoolGradeLevels(
          customSchoolId,
        );
      } catch (_) {
        gradeLevelsRequestFailed = true;
      }
      if (!mounted) return;
      final loadedDocuments = savedDocuments;
      final loadedGradeLevels = savedGradeLevels;
      final gradeLevelsCompleted = record.progress.completedSteps.any(
        (step) => step.toUpperCase() == 'GRADE_LEVELS',
      );
      final shouldLoadDefaults =
          !gradeLevelsRequestFailed &&
          !gradeLevelsCompleted &&
          (loadedGradeLevels == null || loadedGradeLevels.isEmpty);
      setState(() {
        _hydrateFromRecord(record);
        if (widget.initialStep != null) {
          _wizardStep = widget.initialStep!.clamp(0, _steps.length - 1);
        }
        if (loadedGradeLevels != null && loadedGradeLevels.isNotEmpty) {
          _hydrateGradeLevels(loadedGradeLevels);
          _gradeLevelsError = null;
        } else if (gradeLevelsRequestFailed) {
          _gradeLevelsError =
              'The saved class structure could not be loaded. Try again.';
        } else if (gradeLevelsCompleted) {
          _gradeLevelsError =
              'This school has completed class setup, but no saved grade levels were returned.';
        }
        if (loadedDocuments != null) {
          _hydrateDocuments(loadedDocuments);
        }
        _loadingExistingRecord = false;
        _existingRecordError = null;
      });
      if (shouldLoadDefaults) {
        await _loadDefaultGradeLevels();
      }
      if (_region.trim().isNotEmpty) {
        await _loadDistrictsForRegion(_region);
      }
      if (_wizardStep == 8) {
        await _loadReviewRecord();
      }
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loadingExistingRecord = false;
        _existingRecordError =
            'The saved school information could not be loaded. Please try again.';
      });
    }
  }

  Future<void> _loadDefaultGradeLevels() async {
    if (!mounted) return;
    setState(() {
      _loadingGradeLevels = true;
      _gradeLevelsError = null;
    });
    try {
      final result = await PlatformApiClient(
        accessToken: widget.accessToken,
        onRefreshAccessToken: widget.onRefreshAccessToken,
      ).getDefaultGradeLevels();
      if (!mounted) return;
      setState(() {
        _lookups = _lookups.copyWith(
          gradeLevels: result.labels,
          gradeLevelIds: result.ids,
        );
        _loadingGradeLevels = false;
        _gradeLevelsError = result.labels.isEmpty
            ? 'No default grade levels were returned by the platform.'
            : null;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loadingGradeLevels = false;
        _gradeLevelsError =
            'Default grade levels could not be loaded. Try again.';
      });
    }
  }

  Future<void> _retryGradeLevels() async {
    if (_customSchoolId == null) {
      await _loadDefaultGradeLevels();
    } else {
      await _loadExistingSchoolRecord();
    }
  }

  Future<SchoolGradeLevelInfo> _createCustomGradeLevel(
    String gradeLevelName,
    int numberOfStreams,
  ) async {
    final customSchoolId = _customSchoolId?.trim() ?? '';
    if (customSchoolId.isEmpty) {
      throw StateError(
        'Save the school information before adding a custom class.',
      );
    }
    final created = await widget.repository.createCustomGradeLevel(
      customSchoolId: customSchoolId,
      gradeLevelName: gradeLevelName,
      numberOfStreams: numberOfStreams,
    );
    if (!mounted) return created;
    setState(() {
      final labels = <String>{
        ..._lookups.gradeLevels,
        created.gradeLevelName,
      }.toList();
      final ids = <String, int>{
        ..._lookups.gradeLevelIds,
        created.gradeLevelName: created.gradeLevelId,
      };
      _lookups = _lookups.copyWith(gradeLevels: labels, gradeLevelIds: ids);
      _savedGradeLevelIds[created.gradeLevelName] = created.gradeLevelId;
      _customGradeLevels.add(created.gradeLevelName);
    });
    return created;
  }

  Future<void> _loadReviewRecord() async {
    final customSchoolId = _customSchoolId;
    if (customSchoolId == null || customSchoolId.isEmpty) return;
    if (mounted) setState(() => _loadingExistingRecord = true);
    try {
      final record = await widget.repository.getSchoolReviewRecord(
        customSchoolId,
      );
      if (!mounted) return;
      setState(() {
        _hydrateFromRecord(record);
        _wizardStep = 8;
        _loadingExistingRecord = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() => _loadingExistingRecord = false);
      final detail = error.toString().replaceFirst('ClientException: ', '');
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not load school review. $detail')),
      );
    }
  }

  Future<void> _loadLookups({bool forceLive = false}) async {
    if (widget.initialLookups == null) {
      setState(() => _loadingLookups = true);
    }
    final lookups = widget.lookupLoader == null || forceLive
        ? await PlatformApiClient(
            accessToken: widget.accessToken,
            onRefreshAccessToken: widget.onRefreshAccessToken,
          ).getSchoolCreationLookups()
        : await widget.lookupLoader!.call();
    if (!mounted) return;
    setState(() {
      _lookups = lookups.copyWith(
        gradeLevels: _lookups.gradeLevels,
        gradeLevelIds: _lookups.gradeLevelIds,
      );
      // Keep values returned by the school record even when labels differ
      // slightly from the current lookup list.
      if (_gesRegistrationType.isNotEmpty) {
        _gesRegistrationType = _ensureValue(
          _gesRegistrationType,
          lookups.gesRegistrationTypes,
        );
      }
      if (_businessRegistrationType.isNotEmpty) {
        _businessRegistrationType = _ensureValue(
          _businessRegistrationType,
          lookups.businessRegistrationTypes,
        );
      }
      if (_socialWelfareStatus.isNotEmpty) {
        _socialWelfareStatus = _ensureValue(
          _socialWelfareStatus,
          lookups.socialWelfareStatuses,
        );
      }
      if (_academicYear.isNotEmpty) {
        _academicYear = _ensureValue(_academicYear, lookups.academicYears);
      }
      if (_academicTerm.isNotEmpty) {
        _academicTerm = _ensureValue(_academicTerm, lookups.termTypes);
      }
      _country = _ghanaCountryValue(lookups.countries);
      if (_socialMediaPlatform.isNotEmpty) {
        _socialMediaPlatform = _ensureValue(
          _socialMediaPlatform,
          lookups.socialMediaPlatforms,
        );
      }
      _loadingLookups = false;
      if (_region.trim().isEmpty && _savedRegionId != null) {
        _region = _labelForId(lookups.regionIds, _savedRegionId!) ?? _region;
      }
    });
    if (_region.trim().isNotEmpty) {
      await _loadDistrictsForRegion(_region);
    }
  }

  Future<void> _loadDistrictsForRegion(String region) async {
    final regionId = _lookups.regionIds[region];
    if (regionId == null) {
      if (!mounted) return;
      setState(() {
        _loadingDistricts = false;
        _district.clear();
      });
      return;
    }
    setState(() => _loadingDistricts = true);
    try {
      final districtLookups = await PlatformApiClient(
        accessToken: widget.accessToken,
        onRefreshAccessToken: widget.onRefreshAccessToken,
      ).getDistrictLookups(regionId);
      if (!mounted || _region != region) return;
      setState(() {
        _lookups = _lookups.copyWith(
          districts: districtLookups.districts,
          districtIds: districtLookups.districtIds,
        );
        if (_district.text.trim().isEmpty && _savedDistrictId != null) {
          _district.text =
              _labelForId(districtLookups.districtIds, _savedDistrictId!) ?? '';
        } else if (_district.text.trim().isNotEmpty) {
          _district.text = _ensureValue(
            _district.text,
            districtLookups.districts,
          );
        }
        _loadingDistricts = false;
      });
    } catch (_) {
      if (!mounted || _region != region) return;
      setState(() {
        _loadingDistricts = false;
        _district.clear();
      });
    }
  }

  Future<void> _loadCitiesForSearch(String search) async {
    final query = search.trim();
    if (query.length < 2) return;
    setState(() => _loadingCities = true);
    final cityLookups = await PlatformApiClient(
      accessToken: widget.accessToken,
      onRefreshAccessToken: widget.onRefreshAccessToken,
    ).getCityLookups(query);
    if (!mounted) return;
    setState(() {
      _lookups = _lookups.copyWith(
        cities: cityLookups.cities,
        cityIds: cityLookups.cityIds,
      );
      _loadingCities = false;
    });
  }

  String _ensureValue(String current, List<String> values) {
    if (values.contains(current)) return current;
    return values.isEmpty ? current : values.first;
  }

  String? _labelForId(Map<String, int> ids, int id) {
    for (final entry in ids.entries) {
      if (entry.value == id) return entry.key;
    }
    return null;
  }

  @override
  void dispose() {
    for (final controller in [
      _schoolName,
      _motto,
      _yearFounded,
      _gesCode,
      _gesRegistrationDate,
      _gesRegistrationTypeOther,
      _registrationNumber,
      _businessRegistrationDate,
      _businessRegistrationTypeOther,
      _gemisCode,
      _taxIdNumber,
      _socialWelfareNumber,
      _socialWelfareOfficer,
      _socialWelfareDate,
      _houseNumber,
      _streetName,
      _address,
      _ghanaPostAddress,
      _district,
      _gpsLatitude,
      _gpsLongitude,
      _town,
      _phone,
      _phoneNetwork,
      _secondaryPhone,
      _secondaryPhoneNetwork,
      _officePhone,
      _email,
      _website,
      _socialMedia,
      _administratorName,
      _administratorPhone,
      _administratorEmail,
    ]) {
      controller.dispose();
    }
    super.dispose();
  }

  void _openStep(int index) async {
    if (index > _completedSteps) return;
    if (index == 8) {
      await _loadReviewRecord();
      return;
    }
    setState(() => _wizardStep = index);
  }

  Widget _buildWizard() {
    if (_existingRecordError != null) {
      return Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: Card(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(
                    Icons.cloud_off_rounded,
                    color: AppColors.red,
                    size: 34,
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    'Could not open this school',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    _existingRecordError!,
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: AppColors.muted),
                  ),
                  const SizedBox(height: 18),
                  FilledButton.icon(
                    onPressed: _loadExistingSchoolRecord,
                    icon: const Icon(Icons.refresh_rounded),
                    label: const Text('Try again'),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }
    final index = _wizardStep!;
    final gradeRevision = index == 6
        ? _gradeStreams.entries
              .map((entry) => '${entry.key}:${entry.value}')
              .join('|')
        : '';
    return _StepFormDialog(
      key: ValueKey(
        '$index:${_loadingExistingRecord ? 'loading' : 'ready'}:$gradeRevision',
      ),
      embedded: true,
      loadingExistingRecord: _loadingExistingRecord,
      singleStepEdit: widget.singleStepEdit,
      completedSteps: _completedSteps,
      index: index,
      step: _steps[index],
      schoolName: _schoolName,
      motto: _motto,
      yearFounded: _yearFounded,
      gesCode: _gesCode,
      gesRegistrationDate: _gesRegistrationDate,
      gesRegistrationTypeOther: _gesRegistrationTypeOther,
      registrationNumber: _registrationNumber,
      businessRegistrationDate: _businessRegistrationDate,
      businessRegistrationTypeOther: _businessRegistrationTypeOther,
      gemisCode: _gemisCode,
      taxIdNumber: _taxIdNumber,
      socialWelfareNumber: _socialWelfareNumber,
      socialWelfareOfficer: _socialWelfareOfficer,
      socialWelfareDate: _socialWelfareDate,
      houseNumber: _houseNumber,
      streetName: _streetName,
      address: _address,
      ghanaPostAddress: _ghanaPostAddress,
      district: _district,
      gpsLatitude: _gpsLatitude,
      gpsLongitude: _gpsLongitude,
      town: _town,
      phone: _phone,
      phoneNetwork: _phoneNetwork,
      secondaryPhone: _secondaryPhone,
      secondaryPhoneNetwork: _secondaryPhoneNetwork,
      officePhone: _officePhone,
      phoneContacts: _phoneContacts,
      onPhoneContactsChanged: (contacts) {
        _phoneContacts
          ..clear()
          ..addAll(contacts);
      },
      email: _email,
      website: _website,
      socialMedia: _socialMedia,
      administratorName: _administratorName,
      administratorPhone: _administratorPhone,
      administratorEmail: _administratorEmail,
      educationLevel: _educationLevel,
      schoolCategories: _schoolCategories,
      onSchoolCategoriesChanged: (values) {
        _schoolCategories
          ..clear()
          ..addAll(values);
      },
      gesRegistrationType: _gesRegistrationType,
      businessRegistrationType: _businessRegistrationType,
      socialWelfareStatus: _socialWelfareStatus,
      region: _region,
      country: _country,
      lookups: _lookups,
      loadingLookups: _loadingLookups,
      loadingGradeLevels: _loadingGradeLevels,
      gradeLevelsError: _gradeLevelsError,
      onReloadLookups: _retryGradeLevels,
      loadingDistricts: _loadingDistricts,
      loadingCities: _loadingCities,
      levels: _levels,
      onEducationLevelChanged: (value) {
        _educationLevel = value;
        _schoolCategory = _legacyCategoryForEducationLevel(
          value,
          fallback: _schoolCategory,
        );
      },
      onGesRegistrationTypeChanged: (value) => _gesRegistrationType = value,
      onBusinessRegistrationTypeChanged: (value) =>
          _businessRegistrationType = value,
      onSocialWelfareStatusChanged: (value) => _socialWelfareStatus = value,
      onRegionChanged: (value) {
        _region = value;
        _savedRegionId = _lookups.regionIds[value];
        _savedDistrictId = null;
      },
      onRegionSelected: _loadDistrictsForRegion,
      onCountryChanged: (value) => _country = value,
      onCitySearch: _loadCitiesForSearch,
      socialMediaPlatform: _socialMediaPlatform,
      onSocialMediaPlatformChanged: (value) => _socialMediaPlatform = value,
      socialMediaLinks: _socialMediaLinks,
      onSocialMediaLinksChanged: (value) {
        _socialMediaLinks
          ..clear()
          ..addAll(value);
        for (final link in _socialMediaLinks) {
          if (link.handle.trim().isNotEmpty) {
            _socialMediaPlatform = link.platform;
            _socialMedia.text = link.handle;
            break;
          }
        }
      },
      onLevelsChanged: (value) {
        _levels
          ..clear()
          ..addAll(value);
      },
      gradeStreams: _gradeStreams,
      customGradeLevels: _customGradeLevels,
      canCreateCustomGradeLevel:
          _customSchoolId != null && _customSchoolId!.trim().isNotEmpty,
      onCreateCustomGradeLevel: _createCustomGradeLevel,
      onGradeStreamsChanged: (value) {
        _gradeStreams
          ..clear()
          ..addAll(value);
      },
      academicYear: _academicYear,
      academicTerm: _academicTerm,
      termDescription: _termDescription,
      termStartDate: _termStartDate,
      termEndDate: _termEndDate,
      events: _events,
      documents: _documents,
      onCalendarChanged:
          ({
            required academicYear,
            required academicTerm,
            required description,
            required startDate,
            required endDate,
            required events,
          }) {
            _academicYear = academicYear;
            _academicTerm = academicTerm;
            _termDescription = description;
            _termStartDate = startDate;
            _termEndDate = endDate;
            _events
              ..clear()
              ..addAll(events);
          },
      onDocumentsChanged: (value) {
        _documents
          ..clear()
          ..addAll(value);
      },
      onViewDocument: _viewDocument,
      onEditRequested: (targetStep) {
        setState(() => _wizardStep = targetStep);
      },
      onStepSelected: _openStep,
      onCancel: widget.onBack,
      onPrevious: widget.singleStepEdit || index == 0
          ? null
          : () => setState(() => _wizardStep = index - 1),
      onSaved: () async {
        try {
          if (index == 8) {
            await _submitSchool();
            return;
          }
          final progress = await _saveCurrentStep(index);
          widget.onStepSaved?.call();
          if (widget.singleStepEdit) {
            await widget.onStepUpdated?.call();
            return;
          }
          setState(() {
            _applyOnboardingProgress(progress, fallbackNextStep: index + 1);
          });
          if (index == 7) await _loadReviewRecord();
          if (index == 5) await _loadExistingSchoolRecord();
        } catch (error) {
          if (!mounted) return;
          final detail = error.toString().replaceFirst('ClientException: ', '');
          throw StateError('Could not save ${_steps[index].title}. $detail');
        }
      },
      onUnchanged: () async {
        if (widget.singleStepEdit) {
          widget.onBack();
          return;
        }
        if (index == 7) {
          await _loadReviewRecord();
        } else if (mounted) {
          setState(() => _wizardStep = (index + 1).clamp(0, 8));
        }
      },
    );
  }

  Future<SchoolOnboardingProgress> _saveCurrentStep(int index) {
    return widget.repository.saveSchoolOnboardingStep(
      stepIndex: index,
      draft: _onboardingDraft(),
    );
  }

  Future<void> _viewDocument(PlatformFile file) async {
    try {
      final bytes = file.bytes;
      if (bytes != null && bytes.isNotEmpty) {
        await openDocumentBytes(
          bytes,
          _documentContentType(file.name),
          file.name,
        );
        return;
      }
      final documentId = file.identifier?.trim() ?? '';
      final schoolId = _customSchoolId?.trim() ?? '';
      if (documentId.isEmpty || schoolId.isEmpty) {
        throw StateError('The saved document reference is unavailable.');
      }
      prepareDocumentWindow();
      final url = await widget.repository.getSchoolDocumentDownloadUrl(
        customSchoolId: schoolId,
        documentId: documentId,
      );
      await openDocumentUrl(url);
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not open this document.')),
      );
    }
  }

  String _documentContentType(String fileName) {
    final lower = fileName.toLowerCase();
    if (lower.endsWith('.pdf')) return 'application/pdf';
    if (lower.endsWith('.png')) return 'image/png';
    if (lower.endsWith('.jpg') || lower.endsWith('.jpeg')) {
      return 'image/jpeg';
    }
    if (lower.endsWith('.doc')) return 'application/msword';
    if (lower.endsWith('.docx')) {
      return 'application/vnd.openxmlformats-officedocument.wordprocessingml.document';
    }
    return 'application/octet-stream';
  }

  Future<void> _submitSchool() async {
    if (_customSchoolId == null || _customSchoolId!.isEmpty) {
      final progress = await _saveCurrentStep(0);
      widget.onStepSaved?.call();
      _applyOnboardingProgress(progress, fallbackNextStep: 1);
    }
    if (_customSchoolId != null && _customSchoolId!.isNotEmpty) {
      final progress = await _saveCurrentStep(8);
      widget.onStepSaved?.call();
      _applyOnboardingProgress(progress, fallbackNextStep: 8);
      final submitted = await widget.repository.finishSchoolSetup(
        _customSchoolId!,
      );
      widget.onStepSaved?.call();
      _applyOnboardingProgress(submitted.progress, fallbackNextStep: 8);
      if (!mounted) return;
      setState(() => _completedSteps = 9);
      await _showSubmissionSuccess(submitted);
    }
  }

  Future<void> _showSubmissionSuccess(SchoolOnboardingRecord submitted) async {
    final schoolId =
        _text(submitted.data, ['customSchoolId', 'schoolCode', 'code']) ??
        submitted.progress.customSchoolId ??
        _customSchoolId ??
        '';
    final schoolName =
        _text(submitted.data, ['schoolName', 'name']) ??
        _schoolName.text.trim();
    final status =
        _text(submitted.data, ['registrationStatus', 'status']) ??
        submitted.progress.registrationStatus;
    final approved = status.trim().toUpperCase() == 'APPROVED';
    final action = await showDialog<_SubmissionAction>(
      context: context,
      barrierDismissible: false,
      builder: (context) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        contentPadding: const EdgeInsets.fromLTRB(28, 28, 28, 24),
        content: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 64,
                height: 64,
                decoration: const BoxDecoration(
                  color: AppColors.greenSoft,
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  Icons.check_rounded,
                  color: AppColors.green,
                  size: 34,
                ),
              ),
              const SizedBox(height: 18),
              Text(
                approved
                    ? 'School created and approved'
                    : 'School submitted successfully',
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w900,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                approved
                    ? '$schoolName is approved and ready to use.'
                    : '$schoolName has been submitted for approval.',
                textAlign: TextAlign.center,
                style: const TextStyle(color: AppColors.muted, height: 1.45),
              ),
              const SizedBox(height: 18),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: AppColors.background,
                  borderRadius: BorderRadius.circular(11),
                  border: Border.all(color: AppColors.border),
                ),
                child: Column(
                  children: [
                    _SubmissionDetail(label: 'School ID', value: schoolId),
                    const SizedBox(height: 9),
                    _SubmissionDetail(
                      label: 'Status',
                      value: _submissionStatusLabel(status),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 22),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () =>
                          Navigator.pop(context, _SubmissionAction.schools),
                      child: const Text('Back to Schools'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: FilledButton(
                      onPressed: () =>
                          Navigator.pop(context, _SubmissionAction.viewSchool),
                      child: const Text('View School'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
    if (!mounted) return;
    if (action == _SubmissionAction.viewSchool && schoolId.isNotEmpty) {
      widget.onViewCreated?.call(schoolId);
    } else {
      widget.onCreated();
    }
  }

  String _submissionStatusLabel(String status) => status
      .trim()
      .toLowerCase()
      .split('_')
      .where((part) => part.isNotEmpty)
      .map((part) => '${part[0].toUpperCase()}${part.substring(1)}')
      .join(' ');

  void _applyOnboardingProgress(
    SchoolOnboardingProgress progress, {
    required int fallbackNextStep,
  }) {
    _customSchoolId = progress.customSchoolId ?? _customSchoolId;
    _completedSteps = progress.completedStepCount.clamp(0, _steps.length);
    final backendStep = _wizardIndexForBackendStep(progress.currentStep);
    _wizardStep = backendStep ?? fallbackNextStep.clamp(0, _steps.length - 1);
  }

  int? _wizardIndexForBackendStep(String currentStep) {
    const stepIndexes = {
      'BASIC_INFO': 0,
      'REGISTRATION_DETAILS': 1,
      'SOCIAL_WELFARE_COMPLIANCE': 2,
      'ADDRESS': 3,
      'CONTACT_INFO': 4,
      'DOCUMENTS': 5,
      'GRADE_LEVELS': 6,
      'TERM_CALENDAR': 7,
      'REVIEW': 8,
    };
    final normalized = currentStep.trim().toUpperCase();
    if (normalized.isEmpty) return null;
    return stepIndexes[normalized];
  }

  void _hydrateFromRecord(SchoolOnboardingRecord record) {
    final data = record.data;
    _customSchoolId =
        _text(data, ['customSchoolId', 'schoolCode', 'code']) ??
        _customSchoolId;
    _schoolName.text = _text(data, ['schoolName', 'name']) ?? _schoolName.text;
    _yearFounded.text = _text(data, ['yearFounded']) ?? _yearFounded.text;
    _motto.text = _text(data, ['motto']) ?? _motto.text;
    _schoolCategory = _nameOf(data['category']) ?? _schoolCategory;
    final savedCategories = data['categories'];
    _schoolCategories.clear();
    if (savedCategories is List) {
      _schoolCategories.addAll(
        savedCategories.map(_nameOf).whereType<String>(),
      );
    }
    if (_schoolCategories.isEmpty && _schoolCategory.isNotEmpty) {
      _schoolCategories.add(_schoolCategory);
    }
    _educationLevel =
        _nameOf(data['educationLevel']) ??
        _text(data, ['educationLevelName']) ??
        _educationLevel;

    final registration = _mapOf(
      data['registrationDetails'] ?? data['registrationDetail'],
    );
    _gesCode.text =
        _text(registration, [
          'gesRegistrationNumber',
          'registrationNumberGes',
          'registrationNumber',
          'gesNumber',
        ]) ??
        _text(data, [
          'gesRegistrationNumber',
          'registrationNumberGes',
          'registrationNumber',
        ]) ??
        _gesCode.text;
    _gesRegistrationType =
        _nameOf(
          registration['gesRegistrationType'] ??
              registration['registrationType'],
        ) ??
        _gesRegistrationType;
    _registrationNumber.text =
        _text(registration, ['businessRegistrationNumber']) ??
        _registrationNumber.text;
    _businessRegistrationType =
        _nameOf(registration['businessRegistrationType']) ??
        _businessRegistrationType;
    _gesRegistrationTypeOther.text =
        _text(registration, [
          'registrationTypeOther',
          'gesRegistrationTypeOther',
        ]) ??
        '';
    _businessRegistrationTypeOther.text =
        _text(registration, ['businessRegistrationTypeOther']) ?? '';
    _gesRegistrationDate.text = _dateText(
      registration['gesRegistrationDate'],
      fallback: _gesRegistrationDate.text,
    );
    _businessRegistrationDate.text = _dateText(
      registration['businessRegistrationDate'],
      fallback: _businessRegistrationDate.text,
    );
    _gemisCode.text =
        _text(registration, ['gemisCode', 'gemisNumber', 'gemis']) ??
        _text(data, ['gemisCode', 'gemisNumber', 'gemis']) ??
        _gemisCode.text;
    _taxIdNumber.text =
        _text(registration, ['taxIdNumber', 'taxId', 'tinNumber', 'tin']) ??
        _text(data, ['taxIdNumber', 'taxId', 'tinNumber', 'tin']) ??
        _taxIdNumber.text;

    final welfare = _mapOf(data['socialWelfareCompliance']);
    _socialWelfareNumber.text =
        _text(welfare, ['approvalNumber']) ?? _socialWelfareNumber.text;
    _socialWelfareDate.text = _dateText(
      welfare['approvalDate'],
      fallback: _socialWelfareDate.text,
    );
    _socialWelfareOfficer.text =
        _text(welfare, ['approvalOfficerName', 'approvalOfficer']) ??
        _socialWelfareOfficer.text;
    _socialWelfareStatus =
        _nameOf(welfare['complianceStatus']) ?? _socialWelfareStatus;

    final address = _mapOf(data['address']);
    _houseNumber.text = _text(address, ['houseNumber']) ?? _houseNumber.text;
    _streetName.text = _text(address, ['streetName']) ?? _streetName.text;
    _address.text =
        _text(address, ['additionalDirection', 'additionalDirections']) ??
        _address.text;
    final streetAddress = _text(address, ['streetAddress']);
    if (streetAddress != null && streetAddress.isNotEmpty) {
      final parts = streetAddress
          .split(',')
          .map((part) => part.trim())
          .toList();
      if (parts.isNotEmpty && _houseNumber.text.trim().isEmpty) {
        _houseNumber.text = parts.first;
      }
      if (parts.length > 1 && _streetName.text.trim().isEmpty) {
        _streetName.text = parts[1];
      }
      if (parts.length > 2 && _address.text.trim().isEmpty) {
        _address.text = parts.skip(2).join(', ');
      }
      if (parts.length == 1 && _streetName.text.trim().isEmpty) {
        _streetName.text = parts.first;
      }
    }
    _ghanaPostAddress.text =
        _text(address, ['digitalAddress', 'ghanaPostAddress']) ??
        _ghanaPostAddress.text;
    _town.text =
        _nameOf(address['city']) ?? _text(address, ['cityName']) ?? _town.text;
    final district = _mapOf(address['district']);
    final region = _mapOf(address['region']);
    _savedDistrictId =
        _intValue(district['id']) ?? _intValue(address['districtId']);
    _savedRegionId = _intValue(region['id']) ?? _intValue(address['regionId']);
    _district.text =
        _nameOf(address['district']) ??
        _text(address, ['districtName']) ??
        (_savedDistrictId == null
            ? _district.text
            : _labelForId(_lookups.districtIds, _savedDistrictId!) ?? '');
    _region =
        _nameOf(address['region']) ??
        _text(address, ['regionName']) ??
        (_savedRegionId == null
            ? _region
            : _labelForId(_lookups.regionIds, _savedRegionId!) ?? '');
    _country = _nameOf(address['country']) ?? _country;
    final gps = _mapOf(address['gpsLocation']);
    final latitude = address['latitude'] ?? gps['latitude'];
    final longitude = address['longitude'] ?? gps['longitude'];
    if (latitude != null) _gpsLatitude.text = latitude.toString();
    if (longitude != null) _gpsLongitude.text = longitude.toString();

    final contact = _mapOf(data['contactInfo']);
    final personalPhones = _listOf(contact['personalPhoneNumbers']);
    _phoneContacts.clear();
    final savedPhoneNumbers = <String>{};
    for (final phoneValue in personalPhones) {
      final phone = _mapOf(phoneValue);
      final number = _text(phone, ['phoneNumber', 'number']);
      if (number == null || number.isEmpty) continue;
      final normalized = number.replaceAll(RegExp(r'\D'), '');
      if (normalized.isNotEmpty && !savedPhoneNumbers.add(normalized)) continue;
      final savedType = (_text(phone, ['type']) ?? 'mobile').toLowerCase();
      final isLegacyWhatsApp = savedType == 'whatsapp';
      final type = isLegacyWhatsApp ? 'mobile' : savedType;
      final isWhatsApp = phone['isWhatsApp'] == true || isLegacyWhatsApp;
      final isPrimary = _phoneContacts.isEmpty || phone['isPrimary'] == true;
      _phoneContacts.add(
        SchoolPhoneContact(
          number: number,
          type: type,
          isPrimary: isPrimary,
          isWhatsApp: isWhatsApp,
        ),
      );
      if (isPrimary || _phone.text.trim().isEmpty) {
        _phone.text = number;
        _phoneNetwork.text = type;
      } else if (_secondaryPhone.text.trim().isEmpty) {
        _secondaryPhone.text = number;
        _secondaryPhoneNetwork.text = type;
      }
    }
    final workPhones = _listOf(contact['workPhoneNumbers']);
    if (workPhones.isNotEmpty) {
      final savedWorkPhones = <String>[];
      for (final phoneValue in workPhones) {
        final phone = _mapOf(phoneValue);
        final number = _text(phone, ['phoneNumber', 'number']);
        if (number == null || number.isEmpty) continue;
        final normalized = number.replaceAll(RegExp(r'\D'), '');
        if (normalized.isNotEmpty && !savedPhoneNumbers.add(normalized)) {
          continue;
        }
        final savedType = (_text(phone, ['type']) ?? 'office').toLowerCase();
        final isLegacyWhatsApp = savedType == 'whatsapp';
        final type = isLegacyWhatsApp ? 'mobile' : savedType;
        _phoneContacts.add(
          SchoolPhoneContact(
            number: number,
            type: type,
            isWhatsApp: phone['isWhatsApp'] == true || isLegacyWhatsApp,
          ),
        );
        savedWorkPhones.add(number);
      }
      _officePhone.text = savedWorkPhones.join(', ');
    }
    final emails = _listOf(contact['emails'])
        .map((email) => email.toString())
        .where((email) => email.trim().isNotEmpty)
        .toList();
    if (emails.isNotEmpty) _email.text = emails.join(', ');
    _website.text = _text(contact, ['website']) ?? _website.text;
    final socialMedia = _listOf(contact['socialMedia']);
    _socialMediaLinks
      ..clear()
      ..addAll(
        socialMedia
            .map((item) {
              final media = _mapOf(item);
              final platform = _mapOf(media['platform']);
              return SocialMediaContact(
                platform: _text(platform, ['name']) ?? _socialMediaPlatform,
                platformId: _intValue(platform['id']),
                handle: _text(media, ['handle', 'url']) ?? '',
              );
            })
            .where((link) => link.handle.trim().isNotEmpty),
      );
    if (_socialMediaLinks.isNotEmpty) {
      _socialMediaPlatform = _socialMediaLinks.first.platform;
      _socialMedia.text = _socialMediaLinks.first.handle;
    }

    final termCandidate = _firstMapOf(data, const [
      'currentAcademicTerm',
      'academicTerm',
      'termCalendar',
      'termDetails',
      'currentTerm',
    ]);
    final term =
        termCandidate.isNotEmpty ||
            (data['academicYear'] == null &&
                data['termType'] == null &&
                data['events'] == null)
        ? termCandidate
        : data;
    _academicYear =
        _nameOf(term['academicYear']) ??
        _text(term, ['academicYearName', 'academicYearLabel', 'yearName']) ??
        _text(_mapOf(term['academicYear']), ['year']) ??
        _academicYear;
    _academicTerm =
        _nameOf(term['termType']) ??
        _text(term, ['termTypeName', 'academicTermName', 'termName']) ??
        _academicTerm;
    _termDescription = _text(term, ['description']) ?? _termDescription;
    _termStartDate = _parseDateValue(term['startDate']) ?? _termStartDate;
    _termEndDate = _parseDateValue(term['endDate']) ?? _termEndDate;
    final eventItems = _listOf(term['events']).isNotEmpty
        ? _listOf(term['events'])
        : _listOf(data['events']);
    _events
      ..clear()
      ..addAll(
        eventItems.map((item) {
          final event = _mapOf(item);
          final eventName = _text(event, ['name', 'eventName', 'title']) ?? '';
          final eventTypeMap = _mapOf(event['eventType']);
          final eventTypeId =
              _intValue(eventTypeMap['id']) ?? _intValue(event['eventTypeId']);
          final rawType =
              (eventTypeId == null
                  ? null
                  : _labelForId(_lookups.eventTypeIds, eventTypeId)) ??
              _eventTypeLabel(event['eventType']) ??
              _text(event, ['eventTypeName', 'type']);
          final matchedType = _matchingLookupLabel(
            rawType,
            _lookups.eventTypes,
          );
          final matchedName = _matchingLookupLabel(
            eventName,
            _lookups.eventTypes,
          );
          final type = matchedType ?? matchedName ?? 'Other';
          final otherName = type == 'Other' ? eventName : '';
          final eventDate = event['eventDate'] ?? event['date'];
          return _CalendarEvent(
            type: type,
            otherName: otherName,
            description: _text(event, ['description']) ?? '',
            startDate: _parseDateValue(event['startDate'] ?? eventDate),
            endDate: _parseDateValue(event['endDate'] ?? eventDate),
            startTime: _parseTimeValue(
              event['startTime'],
              fallback: '00:00:00',
            ),
            endTime: _parseTimeValue(event['endTime'], fallback: '23:59:59'),
            isSchoolDay: event.containsKey('isSchoolDay')
                ? event['isSchoolDay'] == true
                : null,
          );
        }),
      );

    _documents
      ..clear()
      ..addEntries(
        _listOf(data['documents']).map((item) {
          final document = _mapOf(item);
          final type = _text(document, ['documentType']) ?? 'Document';
          final label = _documentLabel(type);
          return MapEntry(
            label,
            PlatformFile(
              name: _text(document, ['fileName']) ?? '$label uploaded',
              size: _intValue(document['fileSize']) ?? 0,
              identifier: _text(document, ['documentId', 'id']),
            ),
          );
        }),
      );
    _applyOnboardingProgress(
      record.progress,
      fallbackNextStep: _wizardStep ?? _completedSteps,
    );
  }

  void _hydrateGradeLevels(List<SchoolGradeLevelInfo> gradeLevels) {
    _gradeStreams
      ..clear()
      ..addEntries(
        gradeLevels
            .where((grade) => grade.status.toUpperCase() == 'ACTIVE')
            .map(
              (grade) => MapEntry(
                grade.gradeLevelName,
                grade.numberOfStreams.clamp(1, 10),
              ),
            ),
      );
    _savedGradeLevelIds
      ..clear()
      ..addEntries(
        gradeLevels.map(
          (grade) => MapEntry(grade.gradeLevelName, grade.gradeLevelId),
        ),
      );
    _customGradeLevels
      ..clear()
      ..addAll(
        gradeLevels
            .where((grade) => grade.isCustom)
            .map((grade) => grade.gradeLevelName),
      );
    _lookups = _lookups.copyWith(
      gradeLevels: _savedGradeLevelIds.keys.toList(),
      gradeLevelIds: Map.unmodifiable(_savedGradeLevelIds),
    );
    _levels
      ..clear()
      ..addAll(_gradeStreams.keys);
  }

  Map<String, dynamic> _mapOf(dynamic value) {
    if (value is Map<String, dynamic>) return value;
    if (value is Map) {
      return value.map((key, entry) => MapEntry(key.toString(), entry));
    }
    return <String, dynamic>{};
  }

  Map<String, dynamic> _firstMapOf(
    Map<String, dynamic> source,
    List<String> keys,
  ) {
    for (final key in keys) {
      final map = _mapOf(source[key]);
      if (map.isNotEmpty) return map;
    }
    return <String, dynamic>{};
  }

  List<dynamic> _listOf(dynamic value) => value is List ? value : const [];

  String? _text(Map<String, dynamic> map, List<String> keys) {
    for (final key in keys) {
      final value = map[key];
      if (value != null && value.toString().trim().isNotEmpty) {
        return value.toString().trim();
      }
    }
    return null;
  }

  String? _nameOf(dynamic value) {
    if (value is String && value.trim().isNotEmpty) return value.trim();
    final map = _mapOf(value);
    return _text(map, ['name', 'level', 'year', 'status']);
  }

  String? _eventTypeLabel(dynamic value) {
    if (value is String && value.trim().isNotEmpty) return value.trim();
    final map = _mapOf(value);
    return _text(map, [
      'name',
      'eventTypeName',
      'type',
      'label',
      'description',
    ]);
  }

  String? _matchingLookupLabel(String? rawValue, List<String> options) {
    final normalized = _normalizeLookupValue(rawValue);
    if (normalized.isEmpty) return null;
    for (final option in options) {
      if (_normalizeLookupValue(option) == normalized) return option;
    }
    return null;
  }

  String _normalizeLookupValue(String? value) {
    return (value ?? '').trim().toLowerCase().replaceAll(
      RegExp(r'[^a-z0-9]'),
      '',
    );
  }

  int? _intValue(dynamic value) {
    if (value is int) return value;
    if (value is num) return value.toInt();
    if (value is String) return int.tryParse(value);
    return null;
  }

  DateTime? _parseDate(String value) {
    final clean = value.split('T').first.trim();
    final parts = clean.split('-');
    if (parts.length != 3) return null;
    final year = int.tryParse(parts[0]);
    final month = int.tryParse(parts[1]);
    final day = int.tryParse(parts[2]);
    if (year == null || month == null || day == null) return null;
    return DateTime(year, month, day);
  }

  DateTime? _parseDateValue(dynamic value) {
    if (value is List && value.length >= 3) {
      final year = _intValue(value[0]);
      final month = _intValue(value[1]);
      final day = _intValue(value[2]);
      if (year != null && month != null && day != null) {
        return DateTime(year, month, day);
      }
    }
    if (value is Map) {
      final map = _mapOf(value);
      final year = _intValue(map['year']);
      final month = _intValue(map['month']);
      final day = _intValue(map['day']);
      if (year != null && month != null && day != null) {
        return DateTime(year, month, day);
      }
    }
    return _parseDate(value?.toString() ?? '');
  }

  String _parseTimeValue(dynamic value, {required String fallback}) {
    int? hour;
    int? minute;
    int? second;
    if (value is List && value.length >= 2) {
      hour = _intValue(value[0]);
      minute = _intValue(value[1]);
      second = value.length > 2 ? _intValue(value[2]) : 0;
    } else if (value is Map) {
      final map = _mapOf(value);
      hour = _intValue(map['hour']);
      minute = _intValue(map['minute']);
      second = _intValue(map['second']) ?? 0;
    } else if (value != null) {
      final raw = value.toString().trim();
      final arrayMatch = RegExp(
        r'^\[\s*(\d{1,2})\s*,\s*(\d{1,2})(?:\s*,\s*(\d{1,2}))?\s*\]$',
      ).firstMatch(raw);
      if (arrayMatch != null) {
        hour = int.tryParse(arrayMatch.group(1)!);
        minute = int.tryParse(arrayMatch.group(2)!);
        second = int.tryParse(arrayMatch.group(3) ?? '0');
      } else {
        final parts = raw.split(':');
        if (parts.length >= 2) {
          hour = int.tryParse(parts[0]);
          minute = int.tryParse(parts[1]);
          second = parts.length > 2 ? int.tryParse(parts[2]) : 0;
        }
      }
    }
    if (hour == null || minute == null) return fallback;
    return '${hour.clamp(0, 23).toString().padLeft(2, '0')}:'
        '${minute.clamp(0, 59).toString().padLeft(2, '0')}:'
        '${(second ?? 0).clamp(0, 59).toString().padLeft(2, '0')}';
  }

  String _dateText(dynamic value, {required String fallback}) {
    final date = _parseDateValue(value);
    if (date == null) return fallback;
    final month = date.month.toString().padLeft(2, '0');
    final day = date.day.toString().padLeft(2, '0');
    return '${date.year}-$month-$day';
  }

  String _documentLabel(String type) {
    final normalized = type.toUpperCase();
    if (normalized.contains('BUSINESS')) {
      return 'Business registration certificate';
    }
    if (normalized.contains('GES') || normalized.contains('REGISTRATION')) {
      return 'GES registration document';
    }
    if (normalized.contains('SOCIAL')) return 'Social welfare approval';
    if (normalized.contains('CREST') || normalized.contains('LOGO')) {
      return 'School crest or logo';
    }
    if (normalized.contains('PHOTO')) return 'School front photo';
    return type;
  }

  void _hydrateDocuments(List<SchoolDocumentInfo> documents) {
    _documents
      ..clear()
      ..addEntries(
        documents.map((document) {
          final label = _documentLabel(document.documentType);
          return MapEntry(
            label,
            PlatformFile(
              name: document.fileName.isEmpty
                  ? '$label uploaded'
                  : document.fileName,
              size: document.fileSize,
              identifier: document.documentId,
            ),
          );
        }),
      );
  }

  SchoolOnboardingDraft _onboardingDraft() {
    final selectedCategories = _schoolCategories.isEmpty
        ? [
            _legacyCategoryForEducationLevel(
              _educationLevel,
              fallback: _schoolCategory,
            ),
          ]
        : _schoolCategories.toList();
    selectedCategories.sort(
      (a, b) => (_lookups.schoolCategoryIds[a] ?? 0).compareTo(
        _lookups.schoolCategoryIds[b] ?? 0,
      ),
    );
    final schoolCategory = selectedCategories.first;
    return SchoolOnboardingDraft(
      customSchoolId: _customSchoolId,
      schoolName: _schoolName.text.trim().isEmpty
          ? 'New School'
          : _schoolName.text.trim(),
      // Keep a primary category for older clients, alongside all selected categories.
      schoolType: schoolCategory,
      schoolTypeId: _lookups.schoolCategoryIds[schoolCategory],
      schoolCategories: selectedCategories,
      schoolCategoryIds: selectedCategories
          .map((value) => _lookups.schoolCategoryIds[value])
          .whereType<int>()
          .toList(),
      educationLevel: _educationLevel,
      educationLevelId: _lookups.educationLevelIds[_educationLevel],
      yearFounded: int.tryParse(_yearFounded.text.trim()) ?? 0,
      motto: _motto.text.trim(),
      gesRegistrationNumber: _gesCode.text.trim(),
      gesRegistrationType: _gesRegistrationType,
      gesRegistrationTypeId:
          _lookups.gesRegistrationTypeIds[_gesRegistrationType],
      gesRegistrationDate: _gesRegistrationDate.text.trim(),
      gesRegistrationTypeOther:
          _isOtherRegistrationType(
            _gesRegistrationType,
            _lookups.gesRegistrationTypeIds,
            5,
          )
          ? _gesRegistrationTypeOther.text.trim()
          : '',
      businessRegistrationNumber: _registrationNumber.text.trim(),
      businessRegistrationType: _businessRegistrationType,
      businessRegistrationTypeId:
          _lookups.businessRegistrationTypeIds[_businessRegistrationType],
      businessRegistrationDate: _businessRegistrationDate.text.trim(),
      businessRegistrationTypeOther:
          _isOtherRegistrationType(
            _businessRegistrationType,
            _lookups.businessRegistrationTypeIds,
            9,
          )
          ? _businessRegistrationTypeOther.text.trim()
          : '',
      gemisCode: _gemisCode.text.trim(),
      taxIdNumber: _taxIdNumber.text.trim(),
      socialWelfareNumber: _socialWelfareNumber.text.trim(),
      socialWelfareOfficer: _socialWelfareOfficer.text.trim(),
      socialWelfareDate: _socialWelfareDate.text.trim(),
      socialWelfareStatus: _socialWelfareStatus,
      socialWelfareStatusId:
          _lookups.socialWelfareStatusIds[_socialWelfareStatus],
      houseNumber: _houseNumber.text.trim(),
      streetName: _streetName.text.trim(),
      additionalDirection: _address.text.trim(),
      ghanaPostAddress: _ghanaPostAddress.text.trim(),
      town: _town.text.trim(),
      cityId: _lookups.cityIds[_town.text.trim()],
      district: _district.text.trim(),
      districtId: _lookups.districtIds[_district.text.trim()],
      region: _region,
      regionId: _lookups.regionIds[_region],
      country: _country,
      countryId: _lookups.countryIds[_country],
      gpsLatitude: double.tryParse(_gpsLatitude.text.trim()),
      gpsLongitude: double.tryParse(_gpsLongitude.text.trim()),
      phone: _phone.text.trim(),
      phoneNetwork: _phoneNetwork.text.trim(),
      secondaryPhone: _secondaryPhone.text.trim(),
      secondaryPhoneNetwork: _secondaryPhoneNetwork.text.trim(),
      officePhone: _officePhone.text.trim(),
      phoneContacts: List.unmodifiable(_phoneContacts),
      email: _email.text.trim(),
      website: _website.text.trim(),
      socialMedia: _socialMedia.text.trim(),
      socialMediaPlatformId:
          _lookups.socialMediaPlatformIds[_socialMediaPlatform],
      socialMediaLinks: _socialMediaLinks
          .where((link) => link.handle.trim().isNotEmpty)
          .map(
            (link) => SocialMediaContact(
              platform: link.platform,
              platformId: _lookups.socialMediaPlatformIds[link.platform],
              handle: link.handle.trim(),
            ),
          )
          .toList(),
      administratorName: _administratorName.text.trim(),
      administratorPhone: _administratorPhone.text.trim(),
      administratorEmail: _administratorEmail.text.trim(),
      levels: _levels.toList(),
      gradeStreams: Map.unmodifiable(_gradeStreams),
      gradeLevelIds: _lookups.gradeLevelIds,
      customGradeLevels: Set.unmodifiable(_customGradeLevels),
      academicYear: _academicYear,
      academicYearId: _lookups.academicYearIds[_academicYear],
      academicTerm: _academicTerm,
      academicTermId: _lookups.termTypeIds[_academicTerm],
      termDescription: _termDescription,
      termStartDate: _termStartDate,
      termEndDate: _termEndDate,
      events: _events
          .map(
            (event) => SchoolCalendarEventDraft(
              type: event.type,
              otherName: event.otherName,
              description: event.description,
              startDate: event.startDate,
              endDate: event.endDate,
              startTime: event.startTime,
              endTime: event.endTime,
              isSchoolDay: event.isSchoolDay ?? false,
            ),
          )
          .toList(),
      eventTypeIds: _lookups.eventTypeIds,
      documents: _documents.map(
        (label, file) => MapEntry(
          label,
          SchoolDocumentDraft(
            name: file.name,
            size: file.size,
            bytes: file.bytes,
          ),
        ),
      ),
    );
  }

  String _legacyCategoryForEducationLevel(
    String educationLevel, {
    required String fallback,
  }) {
    const categoryByEducationLevel = {
      'kindergarten': 'Kindergarten',
      'early childhood': 'Kindergarten',
      'primary': 'Primary',
      'junior high': 'Junior High School',
      'junior high school': 'Junior High School',
      'basic school': 'Basic School (KG-Primary-JHS)',
      'special education': 'Special School',
      'special school': 'Special School',
    };
    final desired =
        categoryByEducationLevel[educationLevel.trim().toLowerCase()];
    if (desired != null) {
      for (final category in _lookups.schoolCategories) {
        if (category.trim().toLowerCase() == desired.toLowerCase()) {
          return category;
        }
      }
    }
    if (fallback.trim().isNotEmpty) return fallback;
    return desired ?? educationLevel.trim();
  }

  @override
  Widget build(BuildContext context) {
    return _buildWizard();
  }
}

class _WizardRail extends StatelessWidget {
  const _WizardRail({
    required this.steps,
    required this.current,
    required this.completed,
    required this.onSelected,
  });

  final List<_SetupStep> steps;
  final int current;
  final int completed;
  final ValueChanged<int> onSelected;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 220,
      color: Colors.white,
      child: Column(
        children: [
          const Padding(
            padding: EdgeInsets.fromLTRB(18, 20, 18, 14),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'New School',
                    style: TextStyle(fontWeight: FontWeight.w800),
                  ),
                  SizedBox(height: 3),
                  Text(
                    '9 steps to complete',
                    style: TextStyle(color: AppColors.muted, fontSize: 11),
                  ),
                ],
              ),
            ),
          ),
          const Divider(height: 1),
          Expanded(
            child: ListView.builder(
              padding: const EdgeInsets.symmetric(vertical: 8),
              itemCount: steps.length,
              itemBuilder: (context, index) {
                final done = index < completed;
                final active = index == current;
                final enabled = index <= completed;
                return InkWell(
                  onTap: enabled ? () => onSelected(index) : null,
                  child: Container(
                    color: active
                        ? AppColors.green.withValues(alpha: .10)
                        : null,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 10,
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Container(
                          width: 20,
                          height: 20,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: done ? AppColors.green : Colors.white,
                            border: Border.all(
                              width: 2,
                              color: done || active
                                  ? AppColors.green
                                  : AppColors.border,
                            ),
                          ),
                          child: Text(
                            done ? '✓' : '${index + 1}',
                            style: TextStyle(
                              color: done
                                  ? Colors.white
                                  : active
                                  ? AppColors.green
                                  : AppColors.muted,
                              fontSize: 9,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                steps[index].title,
                                style: TextStyle(
                                  color: active
                                      ? AppColors.green
                                      : done
                                      ? const Color(0xFF111827)
                                      : AppColors.muted,
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                done
                                    ? 'Complete'
                                    : active
                                    ? 'In progress'
                                    : 'Not started',
                                style: const TextStyle(
                                  color: AppColors.muted,
                                  fontSize: 10,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _WizardMobileProgress extends StatelessWidget {
  const _WizardMobileProgress({required this.current, required this.total});
  final int current;
  final int total;

  @override
  Widget build(BuildContext context) => Container(
    color: Colors.white,
    padding: const EdgeInsets.fromLTRB(18, 12, 18, 10),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Step ${current + 1} of $total',
          style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 7),
        LinearProgressIndicator(
          value: (current + 1) / total,
          minHeight: 5,
          borderRadius: BorderRadius.circular(8),
          color: AppColors.green,
          backgroundColor: AppColors.border,
        ),
      ],
    ),
  );
}

class _WizardSection extends StatelessWidget {
  const _WizardSection({required this.title, required this.child});
  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    padding: const EdgeInsets.all(18),
    decoration: BoxDecoration(
      color: Colors.white,
      border: Border.all(color: AppColors.border),
      borderRadius: BorderRadius.circular(10),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title.toUpperCase(),
          style: const TextStyle(
            color: AppColors.muted,
            fontSize: 10.5,
            fontWeight: FontWeight.w800,
            letterSpacing: .7,
          ),
        ),
        const SizedBox(height: 14),
        child,
      ],
    ),
  );
}

class _WizardFooter extends StatelessWidget {
  const _WizardFooter({
    required this.index,
    required this.total,
    required this.canSubmit,
    required this.onBack,
    required this.onCancel,
    required this.onContinue,
    this.primaryLabel,
    this.saving = false,
  });

  final int index;
  final int total;
  final bool canSubmit;
  final VoidCallback? onBack;
  final VoidCallback? onCancel;
  final Future<void> Function() onContinue;
  final String? primaryLabel;
  final bool saving;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final compact = constraints.maxWidth < 420;
      final step = primaryLabel == null
          ? Text(
              'Step ${index + 1} of $total',
              style: const TextStyle(
                color: AppColors.muted,
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
              ),
            )
          : null;
      final buttons = Row(
        children: [
          if (onBack != null)
            TextButton.icon(
              onPressed: onBack,
              icon: const Icon(Icons.arrow_back_rounded, size: 16),
              label: const Text('Back'),
            ),
          const Spacer(),
          TextButton(onPressed: onCancel, child: const Text('Cancel')),
          const SizedBox(width: 8),
          FilledButton(
            onPressed: canSubmit && !saving ? onContinue : null,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (saving) ...[
                  const SizedBox(
                    width: 15,
                    height: 15,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Colors.white,
                    ),
                  ),
                  const SizedBox(width: 8),
                ],
                Text(
                  saving
                      ? 'Saving...'
                      : primaryLabel ??
                            (index == total - 1 ? 'Submit' : 'Continue  →'),
                ),
              ],
            ),
          ),
        ],
      );
      return Container(
        padding: EdgeInsets.symmetric(
          horizontal: compact ? 14 : 22,
          vertical: 13,
        ),
        decoration: const BoxDecoration(
          color: Colors.white,
          border: Border(top: BorderSide(color: AppColors.border)),
        ),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: _wizardContentWidth),
            child: compact
                ? Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (step != null) ...[step, const SizedBox(height: 4)],
                      buttons,
                    ],
                  )
                : Row(
                    children: [
                      if (step != null) step,
                      if (onBack != null) const SizedBox(width: 10),
                      Expanded(child: buttons),
                    ],
                  ),
          ),
        ),
      );
    },
  );
}

const double _wizardContentWidth = 820;

class _StepFormDialog extends StatefulWidget {
  const _StepFormDialog({
    super.key,
    this.embedded = false,
    this.loadingExistingRecord = false,
    this.singleStepEdit = false,
    this.completedSteps = 0,
    required this.index,
    required this.step,
    required this.schoolName,
    required this.motto,
    required this.yearFounded,
    required this.gesCode,
    required this.gesRegistrationDate,
    required this.gesRegistrationTypeOther,
    required this.registrationNumber,
    required this.businessRegistrationDate,
    required this.businessRegistrationTypeOther,
    required this.gemisCode,
    required this.taxIdNumber,
    required this.socialWelfareNumber,
    required this.socialWelfareOfficer,
    required this.socialWelfareDate,
    required this.houseNumber,
    required this.streetName,
    required this.address,
    required this.ghanaPostAddress,
    required this.district,
    required this.gpsLatitude,
    required this.gpsLongitude,
    required this.town,
    required this.phone,
    required this.phoneNetwork,
    required this.secondaryPhone,
    required this.secondaryPhoneNetwork,
    required this.officePhone,
    required this.phoneContacts,
    required this.onPhoneContactsChanged,
    required this.email,
    required this.website,
    required this.socialMedia,
    required this.administratorName,
    required this.administratorPhone,
    required this.administratorEmail,
    required this.educationLevel,
    required this.gesRegistrationType,
    required this.businessRegistrationType,
    required this.socialWelfareStatus,
    required this.region,
    required this.country,
    required this.lookups,
    required this.loadingLookups,
    required this.loadingGradeLevels,
    required this.gradeLevelsError,
    required this.onReloadLookups,
    required this.loadingDistricts,
    required this.loadingCities,
    required this.levels,
    required this.onEducationLevelChanged,
    required this.schoolCategories,
    required this.onSchoolCategoriesChanged,
    required this.onGesRegistrationTypeChanged,
    required this.onBusinessRegistrationTypeChanged,
    required this.onSocialWelfareStatusChanged,
    required this.onRegionChanged,
    required this.onRegionSelected,
    required this.onCountryChanged,
    required this.onCitySearch,
    required this.socialMediaPlatform,
    required this.onSocialMediaPlatformChanged,
    required this.socialMediaLinks,
    required this.onSocialMediaLinksChanged,
    required this.onLevelsChanged,
    required this.gradeStreams,
    required this.customGradeLevels,
    required this.canCreateCustomGradeLevel,
    required this.onCreateCustomGradeLevel,
    required this.onGradeStreamsChanged,
    required this.academicYear,
    required this.academicTerm,
    required this.termDescription,
    required this.termStartDate,
    required this.termEndDate,
    required this.events,
    required this.documents,
    required this.onCalendarChanged,
    required this.onDocumentsChanged,
    required this.onViewDocument,
    required this.onEditRequested,
    this.onStepSelected,
    this.onSaved,
    this.onUnchanged,
    this.onCancel,
    this.onPrevious,
  });

  final bool embedded;
  final bool loadingExistingRecord;
  final bool singleStepEdit;
  final int completedSteps;
  final int index;
  final _SetupStep step;
  final TextEditingController schoolName;
  final TextEditingController motto;
  final TextEditingController yearFounded;
  final TextEditingController gesCode;
  final TextEditingController gesRegistrationDate;
  final TextEditingController gesRegistrationTypeOther;
  final TextEditingController registrationNumber;
  final TextEditingController businessRegistrationDate;
  final TextEditingController businessRegistrationTypeOther;
  final TextEditingController gemisCode;
  final TextEditingController taxIdNumber;
  final TextEditingController socialWelfareNumber;
  final TextEditingController socialWelfareOfficer;
  final TextEditingController socialWelfareDate;
  final TextEditingController houseNumber;
  final TextEditingController streetName;
  final TextEditingController address;
  final TextEditingController ghanaPostAddress;
  final TextEditingController district;
  final TextEditingController gpsLatitude;
  final TextEditingController gpsLongitude;
  final TextEditingController town;
  final TextEditingController phone;
  final TextEditingController phoneNetwork;
  final TextEditingController secondaryPhone;
  final TextEditingController secondaryPhoneNetwork;
  final TextEditingController officePhone;
  final List<SchoolPhoneContact> phoneContacts;
  final ValueChanged<List<SchoolPhoneContact>> onPhoneContactsChanged;
  final TextEditingController email;
  final TextEditingController website;
  final TextEditingController socialMedia;
  final TextEditingController administratorName;
  final TextEditingController administratorPhone;
  final TextEditingController administratorEmail;
  final String educationLevel;
  final String gesRegistrationType;
  final String businessRegistrationType;
  final String socialWelfareStatus;
  final String region;
  final String country;
  final SchoolCreationLookups lookups;
  final bool loadingLookups;
  final bool loadingGradeLevels;
  final String? gradeLevelsError;
  final Future<void> Function() onReloadLookups;
  final bool loadingDistricts;
  final bool loadingCities;
  final Set<String> levels;
  final ValueChanged<String> onEducationLevelChanged;
  final Set<String> schoolCategories;
  final ValueChanged<Set<String>> onSchoolCategoriesChanged;
  final ValueChanged<String> onGesRegistrationTypeChanged;
  final ValueChanged<String> onBusinessRegistrationTypeChanged;
  final ValueChanged<String> onSocialWelfareStatusChanged;
  final ValueChanged<String> onRegionChanged;
  final Future<void> Function(String) onRegionSelected;
  final ValueChanged<String> onCountryChanged;
  final Future<void> Function(String) onCitySearch;
  final String socialMediaPlatform;
  final ValueChanged<String> onSocialMediaPlatformChanged;
  final List<SocialMediaContact> socialMediaLinks;
  final ValueChanged<List<SocialMediaContact>> onSocialMediaLinksChanged;
  final ValueChanged<Set<String>> onLevelsChanged;
  final Map<String, int> gradeStreams;
  final Set<String> customGradeLevels;
  final bool canCreateCustomGradeLevel;
  final Future<SchoolGradeLevelInfo> Function(String, int)
  onCreateCustomGradeLevel;
  final ValueChanged<Map<String, int>> onGradeStreamsChanged;
  final String academicYear;
  final String academicTerm;
  final String termDescription;
  final DateTime? termStartDate;
  final DateTime? termEndDate;
  final List<_CalendarEvent> events;
  final Map<String, PlatformFile> documents;
  final _CalendarChanged onCalendarChanged;
  final ValueChanged<Map<String, PlatformFile>> onDocumentsChanged;
  final Future<void> Function(PlatformFile) onViewDocument;
  final ValueChanged<int> onEditRequested;
  final ValueChanged<int>? onStepSelected;
  final Future<void> Function()? onSaved;
  final Future<void> Function()? onUnchanged;
  final VoidCallback? onCancel;
  final VoidCallback? onPrevious;

  @override
  State<_StepFormDialog> createState() => _StepFormDialogState();
}

class _StepFormDialogState extends State<_StepFormDialog> {
  final _formKey = GlobalKey<FormState>();
  late String _educationLevel = widget.educationLevel;
  late final Set<String> _schoolCategories = {...widget.schoolCategories};
  late String _gesRegistrationType = widget.gesRegistrationType;
  late String _businessRegistrationType = widget.businessRegistrationType;
  late String _socialWelfareStatus = widget.socialWelfareStatus;
  late String _region = widget.region;
  late String _country = _ghanaCountryValue(widget.lookups.countries);
  late String _socialMediaPlatform = widget.socialMediaPlatform;
  late final Set<String> _levels = {...widget.levels};
  late final Map<String, int> _gradeStreams = Map<String, int>.fromEntries(
    widget.gradeStreams.entries.where(
      (entry) => !_isSeniorSecondaryGrade(entry.key),
    ),
  );
  late String _academicYear = widget.academicYear;
  late String _academicTerm = widget.academicTerm;
  late final TextEditingController _termDescription = TextEditingController(
    text: widget.termDescription,
  );
  late DateTime? _termStartDate = widget.termStartDate;
  late DateTime? _termEndDate = widget.termEndDate;
  late final List<_CalendarEvent> _events = widget.events
      .map((event) => event.copy())
      .toList();
  late final Map<String, PlatformFile> _documents = {...widget.documents};
  late final List<_SocialMediaFormRow> _socialMediaRows;
  late final List<_SchoolPhoneFormRow> _phoneRows;
  late final List<TextEditingController> _emailRows;
  bool _reviewConfirmed = false;
  bool _saving = false;
  String? _validationMessage;
  late final String _initialSignature;

  @override
  void initState() {
    super.initState();
    _phoneRows = _initialPhoneRows();
    _emailRows = _contactControllers(widget.email.text);
    _socialMediaRows = widget.socialMediaLinks.isNotEmpty
        ? widget.socialMediaLinks
              .map(
                (link) => _SocialMediaFormRow(
                  platform: link.platform,
                  handle: link.handle,
                ),
              )
              .toList()
        : [
            _SocialMediaFormRow(
              platform: _defaultSocialMediaPlatform(),
              handle: widget.socialMedia.text,
            ),
          ];
    _initialSignature = _stepSignature();
  }

  @override
  void dispose() {
    _termDescription.dispose();
    for (final row in _phoneRows) {
      row.dispose();
    }
    for (final controller in _emailRows) {
      controller.dispose();
    }
    for (final row in _socialMediaRows) {
      row.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    _syncContactRows();
    if (widget.index < widget.completedSteps &&
        widget.index < 8 &&
        _stepSignature() == _initialSignature) {
      await widget.onUnchanged?.call();
      return;
    }
    if (_validationMessage != null) {
      setState(() => _validationMessage = null);
    }
    if (!_formKey.currentState!.validate()) {
      setState(() {
        _validationMessage =
            'Check the highlighted required fields before continuing.';
      });
      return;
    }
    if (widget.index == 0 &&
        widget.lookups.schoolCategories.isNotEmpty &&
        _schoolCategories.isEmpty) {
      setState(
        () => _validationMessage = 'Select at least one school category.',
      );
      return;
    }
    if (widget.index == 6 && widget.lookups.gradeLevels.isEmpty) {
      setState(() {
        _validationMessage =
            'Grade levels could not be loaded from the school platform. Retry before continuing.';
      });
      return;
    }
    if (widget.index == 6 && _gradeStreams.isEmpty) {
      setState(() {
        _validationMessage = 'Select at least one grade level.';
      });
      return;
    }
    if (widget.index == 6 &&
        _gradeStreams.keys.any(
          (grade) => widget.lookups.gradeLevelIds[grade] == null,
        )) {
      setState(() {
        _validationMessage =
            'One or more selected grades no longer match the platform records. Reload the grade levels and try again.';
      });
      return;
    }
    if (widget.index == 7) {
      if (widget.lookups.academicYearIds[_academicYear] == null ||
          widget.lookups.termTypeIds[_academicTerm] == null) {
        setState(() {
          _validationMessage =
              'Select an academic year and term supplied by the school platform.';
        });
        return;
      }
      if (_events.any(
        (event) => widget.lookups.eventTypeIds[event.type] == null,
      )) {
        setState(() {
          _validationMessage =
              'Every event must use an event type supplied by the school platform.';
        });
        return;
      }
      if (_termStartDate == null || _termEndDate == null) {
        setState(() {
          _validationMessage = 'Select both the term start and end dates.';
        });
        return;
      }
      if (_termEndDate!.isBefore(_termStartDate!)) {
        setState(() {
          _validationMessage =
              'The term end date must be after the start date.';
        });
        return;
      }
      for (var index = 0; index < _events.length; index++) {
        final event = _events[index];
        final missing = <String>[
          if (event.type.trim().isEmpty) 'event type',
          if (event.type == 'Other' && event.otherName.trim().isEmpty)
            'event name',
          if (event.startDate == null) 'start date',
          if (event.endDate == null) 'end date',
          if (event.isSchoolDay == null) 'whether students attend school',
        ];
        if (missing.isEmpty) continue;
        setState(() {
          _validationMessage =
              'Event ${index + 1} needs: ${missing.join(', ')}.';
        });
        return;
      }
    }
    if (widget.index == 5) {
      final missingDocuments = _requiredSchoolDocumentLabels
          .where((label) => !_documents.containsKey(label))
          .toList();
      if (missingDocuments.isNotEmpty) {
        setState(() {
          _validationMessage =
              'Upload the required documents before continuing: ${missingDocuments.join(', ')}.';
        });
        return;
      }
    }
    if (_saving) return;
    setState(() => _saving = true);
    try {
      widget.onEducationLevelChanged(_educationLevel);
      widget.onSchoolCategoriesChanged(_schoolCategories);
      widget.onGesRegistrationTypeChanged(_gesRegistrationType);
      widget.onBusinessRegistrationTypeChanged(_businessRegistrationType);
      widget.onSocialWelfareStatusChanged(_socialWelfareStatus);
      widget.onRegionChanged(_region);
      _country = _ghanaCountryValue(widget.lookups.countries);
      widget.onCountryChanged(_country);
      final socialLinks = _socialMediaRows
          .where((row) => row.handle.text.trim().isNotEmpty)
          .map(
            (row) => SocialMediaContact(
              platform: row.platform,
              platformId: widget.lookups.socialMediaPlatformIds[row.platform],
              handle: row.handle.text.trim(),
            ),
          )
          .toList();
      if (socialLinks.isNotEmpty) {
        _socialMediaPlatform = socialLinks.first.platform;
        widget.socialMedia.text = socialLinks.first.handle;
      }
      widget.onSocialMediaPlatformChanged(_socialMediaPlatform);
      widget.onSocialMediaLinksChanged(socialLinks);
      widget.onLevelsChanged(_levels);
      widget.onGradeStreamsChanged(_gradeStreams);
      widget.onCalendarChanged(
        academicYear: _academicYear,
        academicTerm: _academicTerm,
        description: _termDescription.text,
        startDate: _termStartDate,
        endDate: _termEndDate,
        events: _events
            .map((event) => event.copy(isDraft: false))
            .toList(growable: false),
      );
      widget.onDocumentsChanged(_documents);
      if (widget.embedded) {
        await widget.onSaved?.call();
      } else if (mounted) {
        Navigator.pop(context, true);
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _validationMessage = error.toString().replaceFirst('Bad state: ', '');
        });
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  String _stepSignature() {
    String date(DateTime? value) => value?.toIso8601String() ?? '';
    final gradeEntries = _gradeStreams.entries.toList()
      ..sort((a, b) => a.key.compareTo(b.key));
    final documentEntries = _documents.entries.toList()
      ..sort((a, b) => a.key.compareTo(b.key));
    final value = switch (widget.index) {
      0 => [
        widget.schoolName.text.trim(),
        _educationLevel,
        _schoolCategories.toList()..sort(),
        widget.yearFounded.text.trim(),
        widget.motto.text.trim(),
      ],
      1 => [
        widget.gesCode.text.trim(),
        _gesRegistrationType,
        widget.gesRegistrationDate.text.trim(),
        if (_isOtherRegistrationType(
          _gesRegistrationType,
          widget.lookups.gesRegistrationTypeIds,
          5,
        ))
          widget.gesRegistrationTypeOther.text.trim(),
        widget.registrationNumber.text.trim(),
        _businessRegistrationType,
        widget.businessRegistrationDate.text.trim(),
        if (_isOtherRegistrationType(
          _businessRegistrationType,
          widget.lookups.businessRegistrationTypeIds,
          9,
        ))
          widget.businessRegistrationTypeOther.text.trim(),
        widget.gemisCode.text.trim(),
        widget.taxIdNumber.text.trim(),
      ],
      2 => [
        widget.socialWelfareNumber.text.trim(),
        widget.socialWelfareOfficer.text.trim(),
        widget.socialWelfareDate.text.trim(),
        _socialWelfareStatus,
      ],
      3 => [
        widget.houseNumber.text.trim(),
        widget.streetName.text.trim(),
        widget.address.text.trim(),
        widget.ghanaPostAddress.text.trim(),
        widget.town.text.trim(),
        widget.district.text.trim(),
        _region,
        _country,
        widget.gpsLatitude.text.trim(),
        widget.gpsLongitude.text.trim(),
      ],
      4 => [
        widget.phone.text.trim(),
        widget.phoneNetwork.text.trim(),
        widget.secondaryPhone.text.trim(),
        widget.secondaryPhoneNetwork.text.trim(),
        for (final row in _phoneRows)
          [row.number.text.trim(), row.type, row.isWhatsApp],
        for (final controller in _emailRows) controller.text.trim(),
        widget.website.text.trim(),
        for (final row in _socialMediaRows)
          [row.platform, row.handle.text.trim()],
      ],
      5 => [
        for (final entry in documentEntries)
          [
            entry.key,
            entry.value.name,
            entry.value.size,
            entry.value.identifier ?? '',
          ],
      ],
      6 => [
        for (final entry in gradeEntries) [entry.key, entry.value],
      ],
      7 => [
        _academicYear,
        _academicTerm,
        _termDescription.text.trim(),
        date(_termStartDate),
        date(_termEndDate),
        for (final event in _events)
          [
            event.type,
            event.otherName.trim(),
            event.description.trim(),
            date(event.startDate),
            date(event.endDate),
            event.startTime,
            event.endTime,
            event.isSchoolDay,
          ],
      ],
      _ => const [],
    };
    return jsonEncode(value);
  }

  bool get _hasUnsavedChanges => _stepSignature() != _initialSignature;

  Future<bool> _confirmLeavingUnsavedStep() async {
    if (!_hasUnsavedChanges || _saving) return true;
    final leave = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        title: const Text('Leave without saving?'),
        content: const Text(
          'You have unsaved changes on this step. If you leave now, those changes will be lost.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Stay here'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppColors.red),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Leave without saving'),
          ),
        ],
      ),
    );
    return leave == true;
  }

  Future<void> _handleCancel() async {
    if (await _confirmLeavingUnsavedStep()) {
      widget.onCancel?.call();
    }
  }

  Future<void> _handlePrevious() async {
    if (await _confirmLeavingUnsavedStep()) {
      widget.onPrevious?.call();
    }
  }

  Future<void> _handleStepSelected(int step) async {
    if (step == widget.index) return;
    if (await _confirmLeavingUnsavedStep()) {
      widget.onStepSelected?.call(step);
    }
  }

  Future<void> _handleDialogCancel() async {
    if (await _confirmLeavingUnsavedStep() && mounted) {
      Navigator.pop(context);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (widget.embedded) return _buildEmbeddedWizard(context);

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) async {
        if (didPop) return;
        await _handleDialogCancel();
      },
      child: AlertDialog(
        title: Text(widget.step.title),
        content: SizedBox(
          width: 620,
          child: Form(
            key: _formKey,
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (_validationMessage != null) ...[
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: AppColors.red.withValues(alpha: .08),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        _validationMessage!,
                        style: const TextStyle(
                          color: AppColors.red,
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                  ],
                  _content(),
                ],
              ),
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: _handleDialogCancel,
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: widget.index == 8 && !_reviewConfirmed ? null : _save,
            child: Text(
              widget.index == 8 ? 'Submit school' : 'Save & continue',
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildEmbeddedWizard(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final showRail = !widget.singleStepEdit && constraints.maxWidth >= 820;
        final form = Form(
          key: _formKey,
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(22),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(
                  maxWidth: _wizardContentWidth,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (widget.loadingExistingRecord) ...[
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: AppColors.greenSoft,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: AppColors.green.withValues(alpha: .18),
                          ),
                        ),
                        child: const Row(
                          children: [
                            SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: AppColors.green,
                              ),
                            ),
                            SizedBox(width: 10),
                            Text(
                              'Loading saved school details...',
                              style: TextStyle(
                                color: AppColors.green,
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 12),
                    ],
                    if (_validationMessage != null) ...[
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: AppColors.red.withValues(alpha: .08),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          _validationMessage!,
                          style: const TextStyle(
                            color: AppColors.red,
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                    ],
                    if (widget.index <= 5)
                      _WizardSection(
                        title: widget.step.title,
                        child: _content(),
                      )
                    else
                      _content(),
                  ],
                ),
              ),
            ),
          ),
        );

        final pane = Column(
          children: [
            if (!showRail && !widget.singleStepEdit)
              _WizardMobileProgress(
                current: widget.index,
                total: _SchoolCreationScreenState._steps.length,
              ),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 15),
              decoration: const BoxDecoration(
                color: Colors.white,
                border: Border(bottom: BorderSide(color: AppColors.border)),
              ),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(
                    maxWidth: _wizardContentWidth,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          TextButton(
                            onPressed: _handleCancel,
                            child: const Text('Onboarding'),
                          ),
                          const Text(
                            '›',
                            style: TextStyle(color: AppColors.muted),
                          ),
                          const SizedBox(width: 6),
                          const Text(
                            'Add New School',
                            style: TextStyle(
                              color: AppColors.muted,
                              fontSize: 12,
                            ),
                          ),
                        ],
                      ),
                      Text(
                        widget.singleStepEdit
                            ? 'Edit ${widget.step.title}'
                            : widget.step.title,
                        style: const TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        widget.step.description,
                        style: const TextStyle(
                          color: AppColors.muted,
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            Expanded(child: form),
            _WizardFooter(
              index: widget.index,
              total: _SchoolCreationScreenState._steps.length,
              canSubmit: widget.index != 8 || _reviewConfirmed,
              onBack: widget.onPrevious == null ? null : _handlePrevious,
              onCancel: _handleCancel,
              onContinue: _save,
              primaryLabel: widget.singleStepEdit ? 'Save Changes' : null,
              saving: _saving,
            ),
          ],
        );

        return PopScope(
          canPop: false,
          onPopInvokedWithResult: (didPop, result) async {
            if (didPop) return;
            await _handleCancel();
          },
          child: ColoredBox(
            color: AppColors.background,
            child: Row(
              children: [
                if (showRail)
                  _WizardRail(
                    steps: _SchoolCreationScreenState._steps,
                    current: widget.index,
                    completed: widget.completedSteps,
                    onSelected: _handleStepSelected,
                  ),
                Expanded(child: pane),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _content() {
    return switch (widget.index) {
      0 => _fields([
        _requiredField(
          'School name',
          widget.schoolName,
          'Enter the registered school name',
        ),
        _dropdown(
          label: 'Education level',
          value: _educationLevel,
          values: widget.lookups.educationLevels,
          onChanged: (value) => setState(() => _educationLevel = value),
        ),
        if (widget.lookups.schoolCategories.isNotEmpty)
          InputDecorator(
            decoration: const InputDecoration(
              labelText: 'School categories',
              helperText: 'Select all categories your school offers.',
              helperMaxLines: 2,
              border: OutlineInputBorder(),
            ),
            child: Column(
              children: [
                for (final category in widget.lookups.schoolCategories)
                  CheckboxListTile(
                    key: ValueKey('school-category-$category'),
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    controlAffinity: ListTileControlAffinity.leading,
                    title: Text(category),
                    value: _schoolCategories.contains(category),
                    onChanged: (checked) => setState(() {
                      if (checked == true) {
                        _schoolCategories.add(category);
                      } else {
                        _schoolCategories.remove(category);
                      }
                    }),
                  ),
              ],
            ),
          ),
        _pair(
          _requiredField(
            'Year founded',
            widget.yearFounded,
            'e.g. 2012',
            keyboardType: TextInputType.number,
          ),
          _mottoField(widget.motto),
        ),
      ]),
      1 => _fields([
        _pair(
          _requiredField(
            'GES registration number',
            widget.gesCode,
            'e.g. GES-PRV-123456',
          ),
          _dropdown(
            label: 'GES registration type',
            value: _gesRegistrationType,
            values: widget.lookups.gesRegistrationTypes,
            onChanged: (value) => setState(() => _gesRegistrationType = value),
          ),
        ),
        if (_isOtherRegistrationType(
          _gesRegistrationType,
          widget.lookups.gesRegistrationTypeIds,
          5,
        ))
          _registrationOtherField(
            'Specify GES registration type',
            widget.gesRegistrationTypeOther,
          ),
        _requiredDateField('GES registration date', widget.gesRegistrationDate),
        _pair(
          _requiredField(
            'Business registration number',
            widget.registrationNumber,
            'e.g. BRN-2024-001234',
          ),
          _dropdown(
            label: 'Business registration type',
            value: _businessRegistrationType,
            values: widget.lookups.businessRegistrationTypes,
            onChanged: (value) =>
                setState(() => _businessRegistrationType = value),
          ),
        ),
        if (_isOtherRegistrationType(
          _businessRegistrationType,
          widget.lookups.businessRegistrationTypeIds,
          9,
        ))
          _registrationOtherField(
            'Specify business registration type',
            widget.businessRegistrationTypeOther,
          ),
        _requiredDateField(
          'Business registration date',
          widget.businessRegistrationDate,
        ),
        _pair(
          _requiredField('GEMIS code', widget.gemisCode, 'e.g. GMS-0042318'),
          _requiredField(
            'Tax ID number / TIN',
            widget.taxIdNumber,
            'e.g. C0012345678',
          ),
        ),
      ]),
      2 => _fields([
        _optionalField(
          'Social welfare approval number',
          widget.socialWelfareNumber,
          'e.g. SWA-2024-0023',
          optional: true,
        ),
        _pair(
          _optionalField(
            'Approval officer name',
            widget.socialWelfareOfficer,
            'Full name of approving officer',
            optional: true,
          ),
          _optionalDateField('Approval date', widget.socialWelfareDate),
        ),
        _dropdown(
          label: 'Compliance status',
          value: _socialWelfareStatus,
          values: widget.lookups.socialWelfareStatuses,
          onChanged: (value) => setState(() => _socialWelfareStatus = value),
          required: false,
        ),
      ]),
      3 => _fields([
        _pair(
          _requiredField('House number', widget.houseNumber, 'e.g. No. 14'),
          _optionalField(
            'Street name',
            widget.streetName,
            'e.g. Banana Inn Road',
            optional: true,
          ),
        ),
        _pair(
          _lockedCountryField(),
          _dropdown(
            label: 'Region',
            value: _region,
            values: widget.lookups.regions,
            onChanged: (value) {
              setState(() {
                _region = value;
                widget.district.clear();
              });
              widget.onRegionChanged(value);
              widget.onRegionSelected(value);
            },
          ),
        ),
        _pair(
          _districtField(),
          _requiredField('City', widget.town, 'e.g. Kumasi'),
        ),
        _requiredField(
          'Additional directions',
          widget.address,
          'Describe how to find the school',
          maxLines: 3,
        ),
        _requiredField(
          'Ghana Post address',
          widget.ghanaPostAddress,
          'e.g. GA-123-4567',
        ),
        _pair(
          _requiredField(
            'GPS latitude',
            widget.gpsLatitude,
            'e.g. 5.5571',
            keyboardType: const TextInputType.numberWithOptions(
              decimal: true,
              signed: true,
            ),
          ),
          _requiredField(
            'GPS longitude',
            widget.gpsLongitude,
            'e.g. -0.1969',
            keyboardType: const TextInputType.numberWithOptions(
              decimal: true,
              signed: true,
            ),
          ),
        ),
      ]),
      4 => _fields([
        _contactSection('Phone numbers', _phoneNumbersEditor()),
        _contactSection(
          'Email addresses',
          _repeatableContactFields(
            title: 'Email address',
            controllers: _emailRows,
            hint: 'admin@school.edu.gh',
            keyboardType: TextInputType.emailAddress,
            addLabel: 'Add another email',
            validator: _optionalEmailValidator,
          ),
        ),
        _contactSection(
          'Social media',
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ..._socialMediaRows.asMap().entries.map(
                (entry) => Padding(
                  padding: EdgeInsets.only(
                    bottom: entry.key == _socialMediaRows.length - 1 ? 0 : 10,
                  ),
                  child: _socialMediaRow(entry.key, entry.value),
                ),
              ),
              const SizedBox(height: 10),
              OutlinedButton.icon(
                onPressed: () => setState(
                  () => _socialMediaRows.add(
                    _SocialMediaFormRow(
                      platform: _defaultSocialMediaPlatform(),
                    ),
                  ),
                ),
                icon: const Icon(Icons.add_rounded, size: 18),
                label: const Text('Add platform'),
              ),
            ],
          ),
        ),
      ]),
      5 => _fields([
        ..._schoolDocumentLabels.map(
          (label) => _UploadTile(
            label: label,
            requiredDocument: _requiredSchoolDocumentLabels.contains(label),
            file: _documents[label],
            onView: widget.onViewDocument,
            onChanged: (file) => setState(() {
              if (file == null) {
                _documents.remove(label);
              } else {
                _documents[label] = file;
              }
              _validationMessage = null;
            }),
          ),
        ),
      ]),
      6 => _GradeLevelSetup(
        streams: _gradeStreams,
        gradeLevels: widget.lookups.gradeLevels,
        customGradeLevels: widget.customGradeLevels,
        canCreateCustomGradeLevel: widget.canCreateCustomGradeLevel,
        onCreateCustomGradeLevel: widget.onCreateCustomGradeLevel,
        loading: widget.loadingGradeLevels,
        error: widget.gradeLevelsError,
        onRetry: widget.onReloadLookups,
        onChanged: (value) => setState(() {
          _gradeStreams
            ..clear()
            ..addAll(value);
          _levels
            ..clear()
            ..addAll(value.keys);
        }),
      ),
      7 => _CalendarSetup(
        academicYear: _academicYear,
        academicTerm: _academicTerm,
        academicYears: widget.lookups.academicYears,
        termTypes: widget.lookups.termTypes,
        eventTypes: widget.lookups.eventTypes,
        description: _termDescription,
        startDate: _termStartDate,
        endDate: _termEndDate,
        events: _events,
        onChanged:
            ({
              required academicYear,
              required academicTerm,
              required description,
              required startDate,
              required endDate,
              required events,
            }) => setState(() {
              _validationMessage = null;
              _academicYear = academicYear;
              _academicTerm = academicTerm;
              _termDescription.text = description;
              _termStartDate = startDate;
              _termEndDate = endDate;
              _events
                ..clear()
                ..addAll(events);
            }),
      ),
      _ => _ReviewSetup(
        schoolName: widget.schoolName.text,
        educationLevel: _educationLevel,
        yearFounded: widget.yearFounded.text,
        motto: widget.motto.text,
        phone: widget.phone.text,
        phoneNetwork: widget.phoneNetwork.text,
        secondaryPhone: widget.secondaryPhone.text,
        secondaryPhoneNetwork: widget.secondaryPhoneNetwork.text,
        officePhone: widget.officePhone.text,
        phoneContacts: widget.phoneContacts,
        email: widget.email.text,
        website: widget.website.text,
        socialMedia: widget.socialMedia.text,
        houseNumber: widget.houseNumber.text,
        streetName: widget.streetName.text,
        address: widget.address.text,
        ghanaPostAddress: widget.ghanaPostAddress.text,
        town: widget.town.text,
        district: widget.district.text,
        region: _region,
        country: _country,
        gesCode: widget.gesCode.text,
        gesRegistrationType: _gesRegistrationType,
        gesRegistrationDate: widget.gesRegistrationDate.text,
        gesRegistrationTypeOther:
            _isOtherRegistrationType(
              _gesRegistrationType,
              widget.lookups.gesRegistrationTypeIds,
              5,
            )
            ? widget.gesRegistrationTypeOther.text.trim()
            : '',
        registrationNumber: widget.registrationNumber.text,
        businessRegistrationType: _businessRegistrationType,
        businessRegistrationDate: widget.businessRegistrationDate.text,
        businessRegistrationTypeOther:
            _isOtherRegistrationType(
              _businessRegistrationType,
              widget.lookups.businessRegistrationTypeIds,
              9,
            )
            ? widget.businessRegistrationTypeOther.text.trim()
            : '',
        gemisCode: widget.gemisCode.text,
        taxIdNumber: widget.taxIdNumber.text,
        socialWelfareNumber: widget.socialWelfareNumber.text,
        socialWelfareOfficer: widget.socialWelfareOfficer.text,
        socialWelfareDate: widget.socialWelfareDate.text,
        socialWelfareStatus: _socialWelfareStatus,
        gradeStreams: _gradeStreams,
        academicYear: _academicYear,
        academicTerm: _academicTerm,
        description: _termDescription.text,
        startDate: _termStartDate,
        endDate: _termEndDate,
        events: _events,
        documents: _documents,
        onViewDocument: widget.onViewDocument,
        confirmed: _reviewConfirmed,
        onConfirmed: (value) => setState(() => _reviewConfirmed = value),
        onEdit: widget.onEditRequested,
      ),
    };
  }

  Widget _fields(List<Widget> fields) => Column(
    children: [
      for (var i = 0; i < fields.length; i++) ...[
        fields[i],
        if (i < fields.length - 1) const SizedBox(height: 14),
      ],
    ],
  );

  Widget _pair(Widget first, Widget second) => LayoutBuilder(
    builder: (context, constraints) {
      if (constraints.maxWidth < 560) {
        return Column(children: [first, const SizedBox(height: 14), second]);
      }
      return Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(child: first),
          const SizedBox(width: 12),
          Expanded(child: second),
        ],
      );
    },
  );

  Widget _contactSection(String title, Widget child) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title.toUpperCase(),
            style: const TextStyle(
              color: AppColors.muted,
              fontSize: 11,
              fontWeight: FontWeight.w800,
              letterSpacing: .6,
            ),
          ),
          const SizedBox(height: 12),
          child,
        ],
      ),
    );
  }

  String _defaultSocialMediaPlatform() {
    final options = widget.lookups.socialMediaPlatforms;
    return options.contains(_socialMediaPlatform) ? _socialMediaPlatform : '';
  }

  Widget _socialMediaRow(int index, _SocialMediaFormRow row) {
    final options = widget.lookups.socialMediaPlatforms;
    final platform = options.contains(row.platform) ? row.platform : '';
    return LayoutBuilder(
      builder: (context, constraints) {
        final compact = constraints.maxWidth < 620;
        final platformField = DropdownButtonFormField<String>(
          isExpanded: true,
          value: platform,
          autovalidateMode: AutovalidateMode.onUserInteraction,
          validator: (selected) =>
              row.handle.text.trim().isNotEmpty &&
                  (selected == null || selected.trim().isEmpty)
              ? 'Select a platform'
              : null,
          decoration: const InputDecoration(
            labelText: 'Platform',
            border: OutlineInputBorder(),
          ),
          items: {'', ...options}
              .map(
                (item) => DropdownMenuItem(
                  value: item,
                  child: Text(item.isEmpty ? 'Select platform' : item),
                ),
              )
              .toList(),
          onChanged: (selected) {
            if (selected != null) {
              setState(() {
                row.platform = selected;
                _socialMediaPlatform = selected;
              });
            }
          },
        );
        final handleField = _optionalField(
          'URL or handle',
          row.handle,
          'URL or handle',
          optional: true,
        );
        final removeButton = IconButton.filledTonal(
          tooltip: 'Remove platform',
          style: IconButton.styleFrom(
            backgroundColor: const Color(0xFFFFE8E8),
            foregroundColor: AppColors.red,
          ),
          onPressed: _socialMediaRows.length == 1
              ? () => setState(() => row.handle.clear())
              : () => setState(() {
                  final removed = _socialMediaRows.removeAt(index);
                  removed.dispose();
                }),
          icon: const Icon(Icons.close_rounded, size: 18),
        );
        if (compact) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              platformField,
              const SizedBox(height: 12),
              handleField,
              Align(alignment: Alignment.centerRight, child: removeButton),
            ],
          );
        }
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(width: 220, child: platformField),
            const SizedBox(width: 12),
            Expanded(child: handleField),
            const SizedBox(width: 8),
            removeButton,
          ],
        );
      },
    );
  }

  Widget _dropdown({
    required String label,
    required String value,
    required List<String> values,
    required ValueChanged<String> onChanged,
    bool required = true,
  }) {
    final options = values.contains(value) ? values : [value, ...values];
    return DropdownButtonFormField<String>(
      value: value,
      autovalidateMode: AutovalidateMode.onUserInteraction,
      validator: required
          ? (selected) =>
                selected == null || selected.trim().isEmpty ? 'Required' : null
          : null,
      decoration: InputDecoration(
        labelText: required ? label : '$label (optional)',
        border: const OutlineInputBorder(),
      ),
      items: options
          .map(
            (item) => DropdownMenuItem(
              value: item,
              child: Text(item.trim().isEmpty ? 'Select $label' : item),
            ),
          )
          .toList(),
      onChanged: (selected) {
        if (selected != null) onChanged(selected);
      },
    );
  }

  Widget _districtField() {
    if (_region.trim().isEmpty) {
      return const InputDecorator(
        decoration: InputDecoration(
          labelText: 'District',
          border: OutlineInputBorder(),
        ),
        child: Text(
          'Select a region first',
          style: TextStyle(color: AppColors.muted),
        ),
      );
    }
    if (widget.loadingDistricts) {
      return const InputDecorator(
        decoration: InputDecoration(
          labelText: 'District',
          border: OutlineInputBorder(),
        ),
        child: Text('Loading districts...'),
      );
    }
    if (widget.lookups.districts.isEmpty) {
      if (widget.district.text.trim().isNotEmpty) {
        return TextFormField(
          controller: widget.district,
          enabled: false,
          decoration: const InputDecoration(
            labelText: 'District',
            border: OutlineInputBorder(),
            helperText: 'Saved district',
          ),
        );
      }
      return const InputDecorator(
        decoration: InputDecoration(
          labelText: 'District',
          border: OutlineInputBorder(),
        ),
        child: Text(
          'No districts available. Select the region again.',
          style: TextStyle(color: AppColors.red),
        ),
      );
    }
    return _dropdown(
      label: 'District',
      value: widget.district.text,
      values: widget.lookups.districts,
      onChanged: (value) => setState(() => widget.district.text = value),
    );
  }

  Widget _lockedCountryField() {
    final country = _ghanaCountryValue(widget.lookups.countries);
    return TextFormField(
      initialValue: country,
      enabled: false,
      decoration: const InputDecoration(
        labelText: 'Country',
        border: OutlineInputBorder(),
        helperText: 'Fixed for Ghanaian schools',
        suffixIcon: Icon(Icons.lock_outline_rounded),
      ),
    );
  }

  Widget _registrationOtherField(
    String label,
    TextEditingController controller,
  ) => TextFormField(
    key: ValueKey(label),
    controller: controller,
    maxLength: 200,
    minLines: 1,
    maxLines: 2,
    validator: (value) {
      final text = value?.trim() ?? '';
      if (text.isEmpty) return 'Specify the type when selecting Other.';
      if (text.length > 200) return 'Use 200 characters or fewer.';
      return null;
    },
    decoration: InputDecoration(
      labelText: label,
      hintText: 'Enter the type shown on the registration document',
      helperText: 'Required when Other is selected.',
      helperMaxLines: 2,
      border: const OutlineInputBorder(),
    ),
  );

  Widget _requiredField(
    String label,
    TextEditingController controller,
    String hint, {
    TextInputType? keyboardType,
    int maxLines = 1,
    ValueChanged<String>? onChanged,
  }) => TextFormField(
    controller: controller,
    keyboardType: keyboardType,
    maxLines: maxLines,
    onChanged: onChanged,
    autovalidateMode: AutovalidateMode.onUserInteraction,
    validator: (value) =>
        value == null || value.trim().isEmpty ? 'Required' : null,
    decoration: InputDecoration(
      labelText: label,
      hintText: hint,
      border: const OutlineInputBorder(),
    ),
  );

  Widget _requiredDateField(String label, TextEditingController controller) =>
      InkWell(
        onTap: () async {
          final current = _parseDate(controller.text);
          final picked = await showDatePicker(
            context: context,
            initialDate: current ?? DateTime.now(),
            firstDate: DateTime(1900),
            lastDate: DateTime.now().add(const Duration(days: 365 * 10)),
          );
          if (picked != null) {
            setState(() => controller.text = _formatDate(picked));
          }
        },
        borderRadius: BorderRadius.circular(9),
        child: IgnorePointer(
          child: TextFormField(
            controller: controller,
            autovalidateMode: AutovalidateMode.onUserInteraction,
            validator: (value) =>
                value == null || value.trim().isEmpty ? 'Required' : null,
            decoration: InputDecoration(
              labelText: label,
              hintText: 'Select date',
              suffixIcon: const Icon(Icons.calendar_month_outlined),
              border: const OutlineInputBorder(),
            ),
          ),
        ),
      );

  Widget _optionalDateField(String label, TextEditingController controller) =>
      TextFormField(
        controller: controller,
        readOnly: true,
        onTap: () async {
          final current = _parseDate(controller.text);
          final picked = await showDatePicker(
            context: context,
            initialDate: current ?? DateTime.now(),
            firstDate: DateTime(1900),
            lastDate: DateTime.now().add(const Duration(days: 365 * 10)),
          );
          if (picked != null) {
            setState(() => controller.text = _formatDate(picked));
          }
        },
        decoration: InputDecoration(
          labelText: '$label (optional)',
          hintText: 'Select date',
          suffixIcon: controller.text.trim().isEmpty
              ? const Icon(Icons.calendar_month_outlined)
              : IconButton(
                  tooltip: 'Clear date',
                  onPressed: () => setState(controller.clear),
                  icon: const Icon(Icons.close_rounded),
                ),
          border: const OutlineInputBorder(),
        ),
      );

  String _formatDate(DateTime value) =>
      '${value.year.toString().padLeft(4, '0')}-${value.month.toString().padLeft(2, '0')}-${value.day.toString().padLeft(2, '0')}';

  DateTime? _parseDate(String value) {
    final parts = value.split('-');
    if (parts.length != 3) return null;
    final year = int.tryParse(parts[0]);
    final month = int.tryParse(parts[1]);
    final day = int.tryParse(parts[2]);
    if (year == null || month == null || day == null) return null;
    return DateTime(year, month, day);
  }

  List<TextEditingController> _contactControllers(String value) {
    final values = value
        .split(',')
        .map((item) => item.trim())
        .where((item) => item.isNotEmpty)
        .toList();
    return (values.isEmpty ? const [''] : values)
        .map((item) => TextEditingController(text: item))
        .toList();
  }

  List<_SchoolPhoneFormRow> _initialPhoneRows() {
    final contacts = widget.phoneContacts.isNotEmpty
        ? widget.phoneContacts
        : <SchoolPhoneContact>[
            if (widget.phone.text.trim().isNotEmpty)
              SchoolPhoneContact(
                number: widget.phone.text.trim(),
                type: widget.phoneNetwork.text.trim().isEmpty
                    ? 'mobile'
                    : widget.phoneNetwork.text.trim(),
                isPrimary: true,
              ),
            if (widget.secondaryPhone.text.trim().isNotEmpty)
              SchoolPhoneContact(
                number: widget.secondaryPhone.text.trim(),
                type: widget.secondaryPhoneNetwork.text.trim().isEmpty
                    ? 'mobile'
                    : widget.secondaryPhoneNetwork.text.trim(),
              ),
            ...widget.officePhone.text
                .split(',')
                .map((number) => number.trim())
                .where((number) => number.isNotEmpty)
                .map(
                  (number) =>
                      SchoolPhoneContact(number: number, type: 'office'),
                ),
          ];
    final seen = <String>{};
    final rows = <_SchoolPhoneFormRow>[];
    for (final contact in contacts) {
      final normalized = contact.number.replaceAll(RegExp(r'\D'), '');
      if (normalized.isNotEmpty && !seen.add(normalized)) continue;
      rows.add(
        _SchoolPhoneFormRow(
          number: contact.number,
          type: contact.type.trim().isEmpty || contact.type == 'whatsapp'
              ? 'mobile'
              : contact.type,
          isWhatsApp: contact.isWhatsApp || contact.type == 'whatsapp',
        ),
      );
    }
    if (rows.isEmpty) rows.add(_SchoolPhoneFormRow(type: 'mobile'));
    return rows;
  }

  void _syncContactRows() {
    final contacts = _phoneRows
        .where((row) => row.number.text.trim().isNotEmpty)
        .toList();
    widget.phone.text = _phoneRows.first.number.text.trim();
    widget.phoneNetwork.text = _phoneRows.first.type;
    widget.secondaryPhone.text = contacts.length > 1
        ? contacts[1].number.text.trim()
        : '';
    widget.secondaryPhoneNetwork.text = contacts.length > 1
        ? contacts[1].type
        : '';
    widget.officePhone.text = contacts
        .skip(1)
        .where((row) => row.type == 'office')
        .map((row) => row.number.text.trim())
        .join(', ');
    widget.onPhoneContactsChanged(
      contacts
          .asMap()
          .entries
          .map(
            (entry) => SchoolPhoneContact(
              number: entry.value.number.text.trim(),
              type: entry.value.type,
              isPrimary: entry.key == 0,
              isWhatsApp: entry.value.isWhatsApp,
            ),
          )
          .toList(growable: false),
    );
    widget.email.text = _emailRows
        .map((controller) => controller.text.trim())
        .where((value) => value.isNotEmpty)
        .join(', ');
  }

  Widget _phoneNumbersEditor() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'The primary number is used first when the school needs to be contacted.',
          style: TextStyle(color: AppColors.muted, fontSize: 13),
        ),
        const SizedBox(height: 14),
        ..._phoneRows.asMap().entries.map(
          (entry) => Padding(
            padding: EdgeInsets.only(
              bottom: entry.key == _phoneRows.length - 1 ? 0 : 10,
            ),
            child: _phoneNumberRow(entry.key, entry.value),
          ),
        ),
        const SizedBox(height: 12),
        OutlinedButton.icon(
          key: const ValueKey('Add another phone'),
          onPressed: () {
            setState(() {
              _phoneRows.add(_SchoolPhoneFormRow(type: 'mobile'));
              _syncContactRows();
            });
          },
          icon: const Icon(Icons.add_rounded, size: 18),
          label: const Text('Add another phone'),
        ),
      ],
    );
  }

  Widget _phoneNumberRow(int index, _SchoolPhoneFormRow row) {
    const types = ['mobile', 'office', 'home', 'other'];
    final type = types.contains(row.type) ? row.type : 'other';
    final numberField = TextFormField(
      key: ValueKey('Phone number $index'),
      controller: row.number,
      keyboardType: TextInputType.phone,
      onChanged: (_) => _syncContactRows(),
      autovalidateMode: AutovalidateMode.onUserInteraction,
      validator: index == 0
          ? (value) => value == null || value.trim().isEmpty ? 'Required' : null
          : null,
      decoration: InputDecoration(
        labelText: index == 0 ? 'Primary phone number' : 'Phone number',
        hintText: '+233 24 000 0000',
        prefixIcon: const Icon(Icons.phone_outlined, size: 19),
        border: const OutlineInputBorder(),
      ),
    );
    final typeField = DropdownButtonFormField<String>(
      key: ValueKey('Phone type $index'),
      isExpanded: true,
      value: type,
      decoration: const InputDecoration(
        labelText: 'Phone type',
        border: OutlineInputBorder(),
      ),
      items: types
          .map(
            (value) => DropdownMenuItem(
              value: value,
              child: Text('${value[0].toUpperCase()}${value.substring(1)}'),
            ),
          )
          .toList(),
      onChanged: (value) {
        if (value == null) return;
        setState(() {
          row.type = value;
          _syncContactRows();
        });
      },
    );
    final whatsAppField = Container(
      constraints: const BoxConstraints(minHeight: 56),
      decoration: BoxDecoration(
        color: Colors.white,
        border: Border.all(color: AppColors.border),
        borderRadius: BorderRadius.circular(8),
      ),
      child: CheckboxListTile(
        key: ValueKey('Phone WhatsApp $index'),
        value: row.isWhatsApp,
        onChanged: (value) {
          setState(() {
            row.isWhatsApp = value ?? false;
            _syncContactRows();
          });
        },
        controlAffinity: ListTileControlAffinity.leading,
        contentPadding: const EdgeInsets.symmetric(horizontal: 10),
        dense: true,
        visualDensity: VisualDensity.compact,
        title: const Text(
          'Uses WhatsApp',
          style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
        ),
      ),
    );
    final primaryBadge = Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: const Color(0xFFE4F3F0),
        borderRadius: BorderRadius.circular(999),
      ),
      child: const Text(
        'PRIMARY',
        style: TextStyle(
          color: AppColors.green,
          fontSize: 10,
          fontWeight: FontWeight.w800,
          letterSpacing: .5,
        ),
      ),
    );
    final removeButton = IconButton.outlined(
      tooltip: 'Remove phone number',
      onPressed: () {
        setState(() {
          final removed = _phoneRows.removeAt(index);
          removed.dispose();
          _syncContactRows();
        });
      },
      icon: const Icon(Icons.close_rounded),
      color: const Color(0xFFDC4C4C),
    );
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFFF8FAFA),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppColors.border),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          if (constraints.maxWidth < 700) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (index == 0)
                  Align(alignment: Alignment.centerLeft, child: primaryBadge),
                if (index == 0) const SizedBox(height: 10),
                numberField,
                const SizedBox(height: 10),
                typeField,
                const SizedBox(height: 10),
                whatsAppField,
                if (index > 0)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Align(
                      alignment: Alignment.centerRight,
                      child: removeButton,
                    ),
                  ),
              ],
            );
          }
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(flex: 3, child: numberField),
              const SizedBox(width: 12),
              Expanded(flex: 2, child: typeField),
              const SizedBox(width: 12),
              SizedBox(width: 170, child: whatsAppField),
              const SizedBox(width: 12),
              if (index == 0)
                Padding(
                  padding: const EdgeInsets.only(top: 16),
                  child: primaryBadge,
                )
              else
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: removeButton,
                ),
            ],
          );
        },
      ),
    );
  }

  String? _optionalEmailValidator(String? value) {
    final email = value?.trim() ?? '';
    if (email.isEmpty) return null;
    final parts = email.split('@');
    if (parts.length != 2 ||
        parts.first.isEmpty ||
        parts.last.isEmpty ||
        !parts.last.contains('.') ||
        parts.last.startsWith('.') ||
        parts.last.endsWith('.')) {
      return 'Enter a valid email address';
    }
    return null;
  }

  Widget _repeatableContactFields({
    required String title,
    required List<TextEditingController> controllers,
    required String hint,
    required TextInputType keyboardType,
    required String addLabel,
    String? Function(String?)? validator,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ...controllers.asMap().entries.map((entry) {
          final index = entry.key;
          final controller = entry.value;
          return Padding(
            padding: EdgeInsets.only(
              bottom: index == controllers.length - 1 ? 0 : 10,
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: TextFormField(
                    key: ValueKey('$title-$index'),
                    controller: controller,
                    keyboardType: keyboardType,
                    autovalidateMode: AutovalidateMode.onUserInteraction,
                    validator: validator,
                    onChanged: (_) => _syncContactRows(),
                    decoration: InputDecoration(
                      labelText: '$title ${index + 1} (optional)',
                      hintText: hint,
                      border: const OutlineInputBorder(),
                    ),
                  ),
                ),
                if (controllers.length > 1) ...[
                  const SizedBox(width: 8),
                  IconButton.outlined(
                    key: ValueKey('remove-$title-$index'),
                    tooltip: 'Remove ${title.toLowerCase()}',
                    onPressed: () {
                      setState(() {
                        final removed = controllers.removeAt(index);
                        removed.dispose();
                        _syncContactRows();
                      });
                    },
                    icon: const Icon(Icons.close_rounded),
                    color: const Color(0xFFDC4C4C),
                  ),
                ],
              ],
            ),
          );
        }),
        const SizedBox(height: 10),
        OutlinedButton.icon(
          key: ValueKey(addLabel),
          onPressed: () {
            setState(() {
              controllers.add(TextEditingController());
              _syncContactRows();
            });
          },
          icon: const Icon(Icons.add_rounded, size: 18),
          label: Text(addLabel),
        ),
      ],
    );
  }

  Widget _optionalField(
    String label,
    TextEditingController controller,
    String hint, {
    TextInputType? keyboardType,
    bool optional = false,
    String? helperText,
  }) => TextFormField(
    controller: controller,
    keyboardType: keyboardType,
    decoration: InputDecoration(
      labelText: optional ? '$label (optional)' : label,
      hintText: hint,
      helperText: helperText,
      border: const OutlineInputBorder(),
    ),
  );

  Widget _mottoField(TextEditingController controller) => TextFormField(
    key: const ValueKey('school-motto'),
    controller: controller,
    keyboardType: TextInputType.multiline,
    textCapitalization: TextCapitalization.sentences,
    minLines: 2,
    maxLines: 4,
    maxLength: 160,
    decoration: const InputDecoration(
      labelText: 'School motto',
      hintText: 'e.g. Knowledge and character',
      helperText: 'A short statement that represents the school.',
      alignLabelWithHint: true,
      border: OutlineInputBorder(),
    ),
  );
}

class _SocialMediaFormRow {
  _SocialMediaFormRow({required this.platform, String handle = ''})
    : handle = TextEditingController(text: handle);

  String platform;
  final TextEditingController handle;

  void dispose() => handle.dispose();
}

class _SchoolPhoneFormRow {
  _SchoolPhoneFormRow({
    String number = '',
    required this.type,
    this.isWhatsApp = false,
  }) : number = TextEditingController(text: number);

  final TextEditingController number;
  String type;
  bool isWhatsApp;

  void dispose() => number.dispose();
}

class _GradeLevelSetup extends StatefulWidget {
  const _GradeLevelSetup({
    required this.streams,
    required this.gradeLevels,
    required this.customGradeLevels,
    required this.canCreateCustomGradeLevel,
    required this.onCreateCustomGradeLevel,
    required this.loading,
    required this.error,
    required this.onRetry,
    required this.onChanged,
  });
  final Map<String, int> streams;
  final List<String> gradeLevels;
  final Set<String> customGradeLevels;
  final bool canCreateCustomGradeLevel;
  final Future<SchoolGradeLevelInfo> Function(String, int)
  onCreateCustomGradeLevel;
  final bool loading;
  final String? error;
  final Future<void> Function() onRetry;
  final ValueChanged<Map<String, int>> onChanged;

  @override
  State<_GradeLevelSetup> createState() => _GradeLevelSetupState();
}

class _GradeLevelSetupState extends State<_GradeLevelSetup> {
  static const groups = {
    'GES kindergarten': ['KG1', 'KG2'],
    'Primary School': [
      'Basic 1',
      'Basic 2',
      'Basic 3',
      'Basic 4',
      'Basic 5',
      'Basic 6',
    ],
    'Junior High School': ['JHS 1', 'JHS 2', 'JHS 3'],
  };

  @override
  Widget build(BuildContext context) {
    if (widget.loading) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.symmetric(vertical: 48),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              CircularProgressIndicator(color: AppColors.green),
              SizedBox(height: 14),
              Text(
                'Loading grade levels from the school platform...',
                style: TextStyle(color: AppColors.muted),
              ),
            ],
          ),
        ),
      );
    }
    if (_supportedGradeLevels.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 40),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Icons.cloud_off_outlined,
                color: AppColors.muted,
                size: 34,
              ),
              const SizedBox(height: 12),
              const Text(
                'Grade levels could not be loaded',
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 5),
              Text(
                widget.error ??
                    'No placeholder grades are being used. Try the live platform again.',
                textAlign: TextAlign.center,
                style: TextStyle(color: AppColors.muted, fontSize: 12),
              ),
              const SizedBox(height: 16),
              OutlinedButton.icon(
                onPressed: widget.onRetry,
                icon: const Icon(Icons.refresh_rounded),
                label: const Text('Retry'),
              ),
            ],
          ),
        ),
      );
    }
    final groupedLevels = _groupedLevels;
    final totalStreams = widget.streams.values.fold(
      0,
      (total, value) => total + value,
    );
    final selectedPreview = _orderedSelectedEntries
        .take(6)
        .map(
          (entry) =>
              '${entry.key} (${entry.value} ${entry.value == 1 ? 'stream' : 'streams'})',
        )
        .join(' · ');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: AppColors.greenSoft,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: AppColors.green.withValues(alpha: .16)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      '${widget.streams.length} grades selected',
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  Text(
                    '$totalStreams total streams',
                    style: const TextStyle(
                      color: AppColors.green,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                widget.streams.isEmpty
                    ? 'Select the grade levels this school currently runs. Streams can be changed later in school settings.'
                    : selectedPreview +
                          (widget.streams.length > 6
                              ? ' · +${widget.streams.length - 6} more'
                              : ''),
                style: const TextStyle(
                  color: AppColors.muted,
                  fontSize: 12,
                  height: 1.4,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        ...groupedLevels.entries.map(
          (group) => Padding(
            padding: const EdgeInsets.only(bottom: 16),
            child: Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: Colors.white,
                border: Border.all(color: AppColors.border),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(9),
                        decoration: BoxDecoration(
                          color: AppColors.greenSoft,
                          borderRadius: BorderRadius.circular(9),
                        ),
                        child: Icon(
                          _categoryIcon(group.key),
                          color: AppColors.green,
                          size: 18,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              group.key,
                              style: const TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            Text(
                              group.key == 'Custom classes'
                                  ? 'School-defined classes, such as Creche or Nursery, appear before KG1.'
                                  : '${_selectedInGroup(group.value)} of ${group.value.length} selected',
                              style: const TextStyle(
                                color: AppColors.muted,
                                fontSize: 11,
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (group.key == 'Custom classes')
                        OutlinedButton.icon(
                          key: const ValueKey('add-custom-grade-level'),
                          onPressed: widget.canCreateCustomGradeLevel
                              ? _showAddCustomGradeLevelDialog
                              : null,
                          icon: const Icon(Icons.add_rounded, size: 18),
                          label: const Text('Add custom class'),
                        )
                      else
                        TextButton(
                          onPressed: () {
                            final next = {...widget.streams};
                            final allSelected = group.value.every(
                              next.containsKey,
                            );
                            for (final grade in group.value) {
                              if (allSelected) {
                                next.remove(grade);
                              } else {
                                next.putIfAbsent(grade, () => 1);
                              }
                            }
                            widget.onChanged(next);
                          },
                          child: Text(
                            group.value.every(widget.streams.containsKey)
                                ? 'Clear'
                                : 'Select all',
                          ),
                        ),
                    ],
                  ),
                  if (group.key == 'Custom classes' &&
                      !widget.canCreateCustomGradeLevel) ...[
                    const SizedBox(height: 8),
                    const Text(
                      'Save the school information first, then add a custom class here.',
                      style: TextStyle(color: AppColors.muted, fontSize: 11),
                    ),
                  ],
                  const SizedBox(height: 12),
                  if (group.key == 'Custom classes' && group.value.isEmpty)
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: AppColors.background,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: AppColors.border),
                      ),
                      child: const Text(
                        'No custom classes have been added yet.',
                        style: TextStyle(color: AppColors.muted, fontSize: 12),
                      ),
                    ),
                  ...group.value.map((grade) {
                    final active = widget.streams.containsKey(grade);
                    final count = widget.streams[grade] ?? 1;
                    return Container(
                      margin: const EdgeInsets.only(bottom: 8),
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: active
                            ? AppColors.green.withValues(alpha: .045)
                            : AppColors.background,
                        border: Border.all(
                          color: active ? AppColors.green : AppColors.border,
                        ),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Row(
                        children: [
                          Checkbox(
                            value: active,
                            onChanged: (selected) {
                              final next = {...widget.streams};
                              selected == true
                                  ? next[grade] = 1
                                  : next.remove(grade);
                              widget.onChanged(next);
                            },
                          ),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  grade,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  active
                                      ? '$count ${count == 1 ? 'stream' : 'streams'} selected'
                                      : 'Not included',
                                  style: TextStyle(
                                    color: active
                                        ? AppColors.green
                                        : AppColors.muted,
                                    fontSize: 10,
                                    fontWeight: FontWeight.w800,
                                    letterSpacing: .4,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          if (active) ...[
                            Container(
                              decoration: BoxDecoration(
                                color: Colors.white,
                                borderRadius: BorderRadius.circular(999),
                                border: Border.all(color: AppColors.border),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  IconButton(
                                    onPressed: count > 1
                                        ? () {
                                            final next = {...widget.streams};
                                            next[grade] = count - 1;
                                            widget.onChanged(next);
                                          }
                                        : null,
                                    icon: const Icon(
                                      Icons.remove_circle_outline_rounded,
                                      size: 20,
                                    ),
                                  ),
                                  SizedBox(
                                    width: 28,
                                    child: Text(
                                      '$count',
                                      textAlign: TextAlign.center,
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w900,
                                      ),
                                    ),
                                  ),
                                  IconButton(
                                    onPressed: count < 10
                                        ? () {
                                            final next = {...widget.streams};
                                            next[grade] = count + 1;
                                            widget.onChanged(next);
                                          }
                                        : null,
                                    icon: const Icon(
                                      Icons.add_circle_outline_rounded,
                                      size: 20,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 8),
                            const Text(
                              'max 10',
                              style: TextStyle(
                                color: AppColors.muted,
                                fontSize: 10,
                              ),
                            ),
                          ],
                        ],
                      ),
                    );
                  }),
                ],
              ),
            ),
          ),
        ),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: AppColors.background,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: AppColors.border),
          ),
          child: const Row(
            children: [
              Icon(Icons.info_outline_rounded, color: AppColors.muted),
              SizedBox(width: 10),
              Expanded(
                child: Text(
                  'A stream represents a separate class for the same grade level. Example: Basic 1 with three classes should be set to 3 streams.',
                  style: TextStyle(
                    color: AppColors.muted,
                    fontSize: 12,
                    height: 1.4,
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  int _selectedInGroup(List<String> grades) =>
      grades.where(widget.streams.containsKey).length;

  List<MapEntry<String, int>> get _orderedSelectedEntries {
    final custom = <MapEntry<String, int>>[];
    final standard = <MapEntry<String, int>>[];
    for (final entry in widget.streams.entries) {
      (widget.customGradeLevels.contains(entry.key) ? custom : standard).add(
        entry,
      );
    }
    return [...custom, ...standard];
  }

  List<String> get _supportedGradeLevels => widget.gradeLevels
      .where((grade) => !_isSeniorSecondaryGrade(grade))
      .toList(growable: false);

  Map<String, List<String>> get _groupedLevels {
    final grouped = <String, List<String>>{
      'Custom classes': <String>[],
      for (final entry in groups.entries) entry.key: <String>[],
    };
    final custom = <String>[];
    final extras = <String>[];
    for (final grade in _supportedGradeLevels) {
      if (widget.customGradeLevels.contains(grade)) {
        custom.add(grade);
        continue;
      }
      final normalized = grade.toLowerCase().replaceAll(' ', '');
      if (normalized.contains('nursery') ||
          normalized.contains('creche') ||
          normalized.contains('crèche') ||
          normalized.startsWith('kg')) {
        grouped['GES kindergarten']!.add(grade);
      } else if (normalized.startsWith('basic')) {
        grouped['Primary School']!.add(grade);
      } else if (normalized.startsWith('jhs')) {
        grouped['Junior High School']!.add(grade);
      } else {
        extras.add(grade);
      }
    }
    grouped['Custom classes'] = custom;
    if (extras.isNotEmpty) grouped['Other'] = extras;
    return {
      for (final entry in grouped.entries)
        if (entry.value.isNotEmpty || entry.key == 'Custom classes')
          entry.key: entry.value,
    };
  }

  IconData _categoryIcon(String category) => switch (category) {
    'GES kindergarten' => Icons.child_care_rounded,
    'Primary School' => Icons.menu_book_rounded,
    'Junior High School' => Icons.school_rounded,
    'Custom classes' => Icons.auto_awesome_outlined,
    _ => Icons.school_outlined,
  };

  Future<void> _showAddCustomGradeLevelDialog() async {
    var gradeName = '';
    var streams = 1;
    var saving = false;
    String? error;
    final created = await showDialog<SchoolGradeLevelInfo>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(18),
          ),
          title: const Text('Add custom class'),
          content: SizedBox(
            width: 480,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Create a school-defined class. Examples include Creche, Nursery 1, and Nursery 2. Custom classes appear before KG1.',
                  style: TextStyle(color: AppColors.muted, height: 1.4),
                ),
                const SizedBox(height: 16),
                TextField(
                  key: const ValueKey('custom-grade-name'),
                  autofocus: true,
                  enabled: !saving,
                  textCapitalization: TextCapitalization.words,
                  onChanged: (value) => gradeName = value,
                  decoration: const InputDecoration(
                    labelText: 'Class name',
                    hintText: 'Example: Nursery 1',
                  ),
                ),
                const SizedBox(height: 14),
                DropdownButtonFormField<int>(
                  key: const ValueKey('custom-grade-stream-count'),
                  value: streams,
                  decoration: const InputDecoration(
                    labelText: 'Number of streams',
                  ),
                  items: List.generate(
                    10,
                    (index) => DropdownMenuItem(
                      value: index + 1,
                      child: Text(
                        '${index + 1} ${index == 0 ? 'stream' : 'streams'}',
                      ),
                    ),
                  ),
                  onChanged: saving
                      ? null
                      : (value) => streams = value ?? streams,
                ),
                if (error != null) ...[
                  const SizedBox(height: 10),
                  Text(
                    error!,
                    style: const TextStyle(
                      color: AppColors.red,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: saving ? null : () => Navigator.pop(dialogContext),
              child: const Text('Cancel'),
            ),
            FilledButton(
              key: const ValueKey('create-custom-grade-level'),
              onPressed: saving
                  ? null
                  : () async {
                      final value = gradeName.trim();
                      if (value.isEmpty) {
                        setDialogState(
                          () => error = 'Enter a name for the custom class.',
                        );
                        return;
                      }
                      if (widget.gradeLevels.any(
                        (grade) => grade.toLowerCase() == value.toLowerCase(),
                      )) {
                        setDialogState(
                          () =>
                              error = 'A class with this name already exists.',
                        );
                        return;
                      }
                      setDialogState(() {
                        saving = true;
                        error = null;
                      });
                      try {
                        final result = await widget.onCreateCustomGradeLevel(
                          value,
                          streams,
                        );
                        if (dialogContext.mounted) {
                          Navigator.pop(dialogContext, result);
                        }
                      } catch (exception) {
                        if (!dialogContext.mounted) return;
                        setDialogState(() {
                          saving = false;
                          error = exception
                              .toString()
                              .replaceFirst('Exception: ', '')
                              .replaceFirst('ClientException: ', '');
                        });
                      }
                    },
              child: saving
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : const Text('Create class'),
            ),
          ],
        ),
      ),
    );
    if (created == null || !mounted) return;
    widget.onChanged({
      ...widget.streams,
      created.gradeLevelName: created.numberOfStreams,
    });
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('${created.gradeLevelName} was added.')),
    );
  }
}

class _CalendarSetup extends StatelessWidget {
  const _CalendarSetup({
    required this.academicYear,
    required this.academicTerm,
    required this.academicYears,
    required this.termTypes,
    required this.eventTypes,
    required this.description,
    required this.startDate,
    required this.endDate,
    required this.events,
    required this.onChanged,
  });

  final String academicYear;
  final String academicTerm;
  final List<String> academicYears;
  final List<String> termTypes;
  final List<String> eventTypes;
  final TextEditingController description;
  final DateTime? startDate;
  final DateTime? endDate;
  final List<_CalendarEvent> events;
  final _CalendarChanged onChanged;

  Future<DateTime?> _pickDate(BuildContext context, DateTime? initial) =>
      showDatePicker(
        context: context,
        firstDate: DateTime(2024),
        lastDate: DateTime(2035),
        initialDate: initial ?? DateTime.now(),
      );
  String _date(DateTime? value) => value == null
      ? 'Select date'
      : '${value.day.toString().padLeft(2, '0')}-${value.month.toString().padLeft(2, '0')}-${value.year}';

  @override
  Widget build(BuildContext context) {
    final academicYearOptions = academicYears.contains(academicYear)
        ? academicYears
        : [academicYear, ...academicYears];
    final termOptions = termTypes.contains(academicTerm)
        ? termTypes
        : [academicTerm, ...termTypes];
    final duration = startDate != null && endDate != null
        ? endDate!.difference(startDate!).inDays + 1
        : null;
    final hasIncompleteEvent = events.any((event) => !event.isComplete);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _CalendarSummary(
          academicYear: academicYear,
          academicTerm: academicTerm,
          duration: duration,
          eventCount: events.length,
        ),
        const SizedBox(height: 16),
        _CalendarCard(
          title: 'Academic Term',
          child: Column(
            children: [
              _ResponsivePair(
                first: DropdownButtonFormField<String>(
                  value: academicYear,
                  autovalidateMode: AutovalidateMode.onUserInteraction,
                  validator: (value) =>
                      value == null || value.trim().isEmpty ? 'Required' : null,
                  decoration: const InputDecoration(labelText: 'Academic Year'),
                  items: academicYearOptions
                      .map(
                        (value) => DropdownMenuItem(
                          value: value,
                          child: Text(
                            value.isEmpty ? 'Select academic year' : value,
                          ),
                        ),
                      )
                      .toList(),
                  onChanged: (value) => onChanged(
                    academicYear: value!,
                    academicTerm: academicTerm,
                    description: description.text,
                    startDate: startDate,
                    endDate: endDate,
                    events: events,
                  ),
                ),
                second: DropdownButtonFormField<String>(
                  value: academicTerm,
                  autovalidateMode: AutovalidateMode.onUserInteraction,
                  validator: (value) =>
                      value == null || value.trim().isEmpty ? 'Required' : null,
                  decoration: const InputDecoration(labelText: 'Term'),
                  items: termOptions
                      .map(
                        (value) => DropdownMenuItem(
                          value: value,
                          child: Text(
                            value.isEmpty ? 'Select academic term' : value,
                          ),
                        ),
                      )
                      .toList(),
                  onChanged: (value) => onChanged(
                    academicYear: academicYear,
                    academicTerm: value!,
                    description: description.text,
                    startDate: startDate,
                    endDate: endDate,
                    events: events,
                  ),
                ),
              ),
              const SizedBox(height: 14),
              _ResponsivePair(
                first: _DateControl(
                  label: 'Start Date',
                  value: _date(startDate),
                  onTap: () async {
                    final value = await _pickDate(context, startDate);
                    if (value != null) {
                      onChanged(
                        academicYear: academicYear,
                        academicTerm: academicTerm,
                        description: description.text,
                        startDate: value,
                        endDate: endDate,
                        events: events,
                      );
                    }
                  },
                ),
                second: _DateControl(
                  label: 'End Date',
                  value: _date(endDate),
                  onTap: () async {
                    final value = await _pickDate(context, endDate);
                    if (value != null) {
                      onChanged(
                        academicYear: academicYear,
                        academicTerm: academicTerm,
                        description: description.text,
                        startDate: startDate,
                        endDate: value,
                        events: events,
                      );
                    }
                  },
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        _CalendarCard(
          title: 'Events (optional)',
          action: OutlinedButton.icon(
            onPressed: hasIncompleteEvent
                ? null
                : () {
                    final next = [
                      _CalendarEvent(type: '', isDraft: true),
                      ...events,
                    ];
                    onChanged(
                      academicYear: academicYear,
                      academicTerm: academicTerm,
                      description: description.text,
                      startDate: startDate,
                      endDate: endDate,
                      events: next,
                    );
                  },
            icon: const Icon(Icons.add_rounded, size: 18),
            label: Text(
              hasIncompleteEvent ? 'Complete open event first' : 'Add event',
            ),
          ),
          child: events.isEmpty
              ? const _EmptyCalendarEvents()
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (hasIncompleteEvent) ...[
                      const Text(
                        'Complete or delete the open event before adding another.',
                        style: TextStyle(
                          color: AppColors.muted,
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 10),
                    ],
                    ...events.asMap().entries.map(
                      (entry) => _EventEditor(
                        index: entry.key,
                        event: entry.value,
                        eventTypes: eventTypes,
                        onChanged: (event) {
                          final next = [...events];
                          next[entry.key] = event.copy(
                            isDraft: !event.isComplete,
                          );
                          onChanged(
                            academicYear: academicYear,
                            academicTerm: academicTerm,
                            description: description.text,
                            startDate: startDate,
                            endDate: endDate,
                            events: next,
                          );
                        },
                        onDelete: () {
                          final next = [...events]..removeAt(entry.key);
                          onChanged(
                            academicYear: academicYear,
                            academicTerm: academicTerm,
                            description: description.text,
                            startDate: startDate,
                            endDate: endDate,
                            events: next,
                          );
                        },
                      ),
                    ),
                  ],
                ),
        ),
      ],
    );
  }
}

class _ResponsivePair extends StatelessWidget {
  const _ResponsivePair({required this.first, required this.second});
  final Widget first;
  final Widget second;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth < 560) {
          return Column(children: [first, const SizedBox(height: 14), second]);
        }
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: first),
            const SizedBox(width: 12),
            Expanded(child: second),
          ],
        );
      },
    );
  }
}

class _CalendarSummary extends StatelessWidget {
  const _CalendarSummary({
    required this.academicYear,
    required this.academicTerm,
    required this.duration,
    required this.eventCount,
  });
  final String academicYear;
  final String academicTerm;
  final int? duration;
  final int eventCount;

  @override
  Widget build(BuildContext context) {
    final items = [
      ('Academic Year', academicYear, Icons.date_range_rounded),
      ('Term', academicTerm, Icons.school_rounded),
      (
        'Duration',
        duration == null ? 'Select dates' : '$duration days',
        Icons.timelapse_rounded,
      ),
      ('Events', '$eventCount added', Icons.event_available_rounded),
    ];
    return LayoutBuilder(
      builder: (context, constraints) {
        final columns = constraints.maxWidth >= 700 ? 4 : 2;
        const gap = 10.0;
        final width = (constraints.maxWidth - (columns - 1) * gap) / columns;
        return Wrap(
          spacing: gap,
          runSpacing: gap,
          children: items
              .map(
                (item) => SizedBox(
                  width: width,
                  child: Container(
                    padding: const EdgeInsets.all(13),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: AppColors.border),
                    ),
                    child: Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(
                            color: AppColors.greenSoft,
                            borderRadius: BorderRadius.circular(9),
                          ),
                          child: Icon(
                            item.$3,
                            color: AppColors.green,
                            size: 18,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                item.$1.toUpperCase(),
                                style: const TextStyle(
                                  color: AppColors.muted,
                                  fontSize: 9,
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: .5,
                                ),
                              ),
                              const SizedBox(height: 3),
                              Text(
                                item.$2,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w800,
                                  fontSize: 12,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              )
              .toList(),
        );
      },
    );
  }
}

class _CalendarCard extends StatelessWidget {
  const _CalendarCard({required this.title, required this.child, this.action});
  final String title;
  final Widget child;
  final Widget? action;

  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(12),
      border: Border.all(color: AppColors.border),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                title,
                style: const TextStyle(fontWeight: FontWeight.w900),
              ),
            ),
            if (action != null) action!,
          ],
        ),
        const SizedBox(height: 14),
        child,
      ],
    ),
  );
}

class _EmptyCalendarEvents extends StatelessWidget {
  const _EmptyCalendarEvents();

  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    padding: const EdgeInsets.all(18),
    decoration: BoxDecoration(
      color: AppColors.background,
      borderRadius: BorderRadius.circular(10),
      border: Border.all(color: AppColors.border),
    ),
    child: const Row(
      children: [
        Icon(Icons.event_note_outlined, color: AppColors.muted),
        SizedBox(width: 10),
        Expanded(
          child: Text(
            'No events added yet. Add mid-term holidays, Christmas breaks, sports days, or school-specific events.',
            style: TextStyle(color: AppColors.muted, fontSize: 12, height: 1.4),
          ),
        ),
      ],
    ),
  );
}

class _DateControl extends StatelessWidget {
  const _DateControl({
    required this.label,
    required this.value,
    required this.onTap,
  });
  final String label;
  final String value;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => InkWell(
    onTap: onTap,
    borderRadius: BorderRadius.circular(9),
    child: InputDecorator(
      decoration: InputDecoration(
        labelText: label,
        suffixIcon: const Icon(Icons.calendar_month_outlined),
      ),
      child: Text(displayPublicIds(value)),
    ),
  );
}

class _EventEditor extends StatelessWidget {
  const _EventEditor({
    required this.index,
    required this.event,
    required this.eventTypes,
    required this.onChanged,
    required this.onDelete,
  });
  final int index;
  final _CalendarEvent event;
  final List<String> eventTypes;
  final ValueChanged<_CalendarEvent> onChanged;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final options = {'', ...eventTypes}.toList();
    final value = options.contains(event.type) ? event.type : '';
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.background,
        border: Border.all(color: AppColors.border),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        children: [
          Row(
            children: [
              Container(
                width: 30,
                height: 30,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: AppColors.greenSoft,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  '${index + 1}',
                  style: const TextStyle(
                    color: AppColors.green,
                    fontWeight: FontWeight.w900,
                    fontSize: 12,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: DropdownButtonFormField<String>(
                  value: value,
                  autovalidateMode: AutovalidateMode.onUserInteraction,
                  validator: (selected) =>
                      selected == null || selected.trim().isEmpty
                      ? 'Required'
                      : null,
                  decoration: const InputDecoration(labelText: 'Event Type'),
                  items: options
                      .map(
                        (value) => DropdownMenuItem(
                          value: value,
                          child: Text(
                            value.isEmpty ? 'Select event type' : value,
                          ),
                        ),
                      )
                      .toList(),
                  onChanged: (value) => onChanged(event.copy(type: value)),
                ),
              ),
              const SizedBox(width: 8),
              IconButton(
                tooltip: 'Delete event',
                onPressed: onDelete,
                icon: const Icon(
                  Icons.delete_outline_rounded,
                  color: AppColors.red,
                ),
              ),
            ],
          ),
          if (event.type == 'Other') ...[
            const SizedBox(height: 10),
            TextFormField(
              initialValue: event.otherName,
              decoration: const InputDecoration(labelText: 'Specify event'),
              onChanged: (value) => onChanged(event.copy(otherName: value)),
            ),
          ],
          const SizedBox(height: 10),
          TextFormField(
            initialValue: event.description,
            maxLines: 2,
            decoration: const InputDecoration(
              labelText: 'Event Description',
              hintText: 'Describe this event',
            ),
            onChanged: (value) => onChanged(event.copy(description: value)),
          ),
          const SizedBox(height: 10),
          _ResponsivePair(
            first: _DateControl(
              label: 'Event Start Date',
              value: event.startDate == null ? 'Select date' : event.shortStart,
              onTap: () async {
                final value = await showDatePicker(
                  context: context,
                  firstDate: DateTime(2024),
                  lastDate: DateTime(2035),
                  initialDate: event.startDate ?? DateTime.now(),
                );
                if (value != null) onChanged(event.copy(startDate: value));
              },
            ),
            second: _DateControl(
              label: 'Event End Date',
              value: event.endDate == null ? 'Select date' : event.shortEnd,
              onTap: () async {
                final value = await showDatePicker(
                  context: context,
                  firstDate: DateTime(2024),
                  lastDate: DateTime(2035),
                  initialDate: event.endDate ?? DateTime.now(),
                );
                if (value != null) onChanged(event.copy(endDate: value));
              },
            ),
          ),
          const SizedBox(height: 10),
          _ResponsivePair(
            first: _DateControl(
              label: 'Start Time',
              value: _displayTime(event.startTime),
              onTap: () async {
                final value = await showTimePicker(
                  context: context,
                  initialTime: _parseTime(event.startTime),
                );
                if (value != null) {
                  onChanged(event.copy(startTime: _apiTime(value)));
                }
              },
            ),
            second: _DateControl(
              label: 'End Time',
              value: _displayTime(event.endTime),
              onTap: () async {
                final value = await showTimePicker(
                  context: context,
                  initialTime: _parseTime(event.endTime),
                );
                if (value != null) {
                  onChanged(event.copy(endTime: _apiTime(value)));
                }
              },
            ),
          ),
          const SizedBox(height: 10),
          FormField<bool>(
            key: ValueKey(
              'event-school-attendance-$index-${event.isSchoolDay}',
            ),
            initialValue: event.isSchoolDay,
            autovalidateMode: AutovalidateMode.onUserInteraction,
            validator: (value) => value == null ? 'Select Yes or No' : null,
            builder: (field) => Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Are students expected to attend school? *',
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 10,
                  children: [
                    ChoiceChip(
                      label: const Text('Yes'),
                      selected: event.isSchoolDay == true,
                      onSelected: (_) {
                        field.didChange(true);
                        onChanged(event.copy(isSchoolDay: true));
                      },
                    ),
                    ChoiceChip(
                      label: const Text('No'),
                      selected: event.isSchoolDay == false,
                      onSelected: (_) {
                        field.didChange(false);
                        onChanged(event.copy(isSchoolDay: false));
                      },
                    ),
                  ],
                ),
                if (field.hasError) ...[
                  const SizedBox(height: 6),
                  Text(
                    field.errorText!,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                      fontSize: 12,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  TimeOfDay _parseTime(String value) {
    final parts = value.split(':');
    return TimeOfDay(
      hour: parts.isNotEmpty ? int.tryParse(parts[0]) ?? 0 : 0,
      minute: parts.length > 1 ? int.tryParse(parts[1]) ?? 0 : 0,
    );
  }

  String _apiTime(TimeOfDay value) =>
      '${value.hour.toString().padLeft(2, '0')}:${value.minute.toString().padLeft(2, '0')}:00';

  String _displayTime(String value) {
    final time = _parseTime(value);
    final hour = time.hourOfPeriod == 0 ? 12 : time.hourOfPeriod;
    final minute = time.minute.toString().padLeft(2, '0');
    return '$hour:$minute ${time.period == DayPeriod.am ? 'AM' : 'PM'}';
  }
}

class _ReviewSetup extends StatelessWidget {
  const _ReviewSetup({
    required this.schoolName,
    required this.educationLevel,
    required this.yearFounded,
    required this.motto,
    required this.phone,
    required this.phoneNetwork,
    required this.secondaryPhone,
    required this.secondaryPhoneNetwork,
    required this.officePhone,
    required this.phoneContacts,
    required this.email,
    required this.website,
    required this.socialMedia,
    required this.houseNumber,
    required this.streetName,
    required this.address,
    required this.ghanaPostAddress,
    required this.town,
    required this.district,
    required this.region,
    required this.country,
    required this.gesCode,
    required this.gesRegistrationType,
    required this.gesRegistrationDate,
    required this.gesRegistrationTypeOther,
    required this.registrationNumber,
    required this.businessRegistrationType,
    required this.businessRegistrationDate,
    required this.businessRegistrationTypeOther,
    required this.gemisCode,
    required this.taxIdNumber,
    required this.socialWelfareNumber,
    required this.socialWelfareOfficer,
    required this.socialWelfareDate,
    required this.socialWelfareStatus,
    required this.gradeStreams,
    required this.academicYear,
    required this.academicTerm,
    required this.description,
    required this.startDate,
    required this.endDate,
    required this.events,
    required this.documents,
    required this.onViewDocument,
    required this.confirmed,
    required this.onConfirmed,
    required this.onEdit,
  });
  final String schoolName,
      educationLevel,
      yearFounded,
      motto,
      phone,
      phoneNetwork,
      secondaryPhone,
      secondaryPhoneNetwork,
      officePhone,
      email,
      website,
      socialMedia,
      houseNumber,
      streetName,
      address,
      ghanaPostAddress,
      town,
      district,
      region,
      country,
      gesCode,
      gesRegistrationType,
      gesRegistrationDate,
      gesRegistrationTypeOther,
      registrationNumber,
      businessRegistrationType,
      businessRegistrationDate,
      businessRegistrationTypeOther,
      gemisCode,
      taxIdNumber,
      socialWelfareNumber,
      socialWelfareOfficer,
      socialWelfareDate,
      socialWelfareStatus,
      academicYear,
      academicTerm,
      description;
  final List<SchoolPhoneContact> phoneContacts;
  final Map<String, int> gradeStreams;
  final DateTime? startDate, endDate;
  final List<_CalendarEvent> events;
  final Map<String, PlatformFile> documents;
  final Future<void> Function(PlatformFile) onViewDocument;
  final bool confirmed;
  final ValueChanged<bool> onConfirmed;
  final ValueChanged<int> onEdit;

  String _date(DateTime? value) =>
      value == null ? 'Not provided' : _previewDate(value);

  List<(String, String)> get _gradeRows {
    if (gradeStreams.isEmpty) {
      return const [('Grade Levels', 'No grade levels configured')];
    }
    final rows = gradeStreams.entries
        .take(13)
        .map(
          (entry) => (
            entry.key,
            '${entry.value} stream${entry.value == 1 ? '' : 's'}',
          ),
        )
        .toList();
    if (gradeStreams.length > 13) {
      rows.add(('Total Grades', '${gradeStreams.length} grades configured'));
    }
    return rows;
  }

  List<(String, String)> get _academicTermRows {
    return <(String, String)>[
      ('Academic Year', academicYear),
      ('Academic Term', academicTerm),
      ('Start Date', _date(startDate)),
      ('End Date', _date(endDate)),
      ('Events', '${events.length} ${events.length == 1 ? 'event' : 'events'}'),
    ];
  }

  List<(String, String)> get _documentRows {
    return _schoolDocumentLabels.map((label) {
      final file = documents[label];
      final required = _requiredSchoolDocumentLabels.contains(label);
      final title = _titleCase(label);
      if (file == null) {
        return (title, required ? 'Required - not uploaded' : 'Not uploaded');
      }
      return (title, '${file.name} · ${_formatSize(file.size)}');
    }).toList();
  }

  String _titleCase(String value) => value
      .split(' ')
      .map((word) {
        if (word.isEmpty) return word;
        return '${word[0].toUpperCase()}${word.substring(1)}';
      })
      .join(' ');

  String _formatSize(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }

  @override
  Widget build(BuildContext context) => Column(
    children: [
      Container(
        margin: const EdgeInsets.only(bottom: 14),
        decoration: BoxDecoration(
          color: AppColors.amber.withValues(alpha: .10),
          borderRadius: BorderRadius.circular(12),
        ),
        child: const ListTile(
          leading: Icon(Icons.info_outline_rounded, color: AppColors.amber),
          title: Text(
            'Set up two users for fee approvals',
            style: TextStyle(fontWeight: FontWeight.w800),
          ),
          subtitle: Text(
            'One person prepares fees and a different Administrator or Headmaster approves them. '
            'The preparer can be a Bursar. You can finish setup and invite the second user later.',
          ),
        ),
      ),
      _ReviewSection(
        title: 'School Information',
        step: 0,
        onEdit: onEdit,
        rows: [
          ('School Name', schoolName),
          ('Custom School ID', 'Generated on submission'),
          ('Education Level', educationLevel),
          ('Year Founded', yearFounded),
          ('School Motto', motto),
          ('Registration Status', 'In progress'),
        ],
      ),
      _ReviewSection(
        title: 'Contact Information',
        step: 4,
        onEdit: onEdit,
        rows: [
          if (phoneContacts.isNotEmpty)
            ...phoneContacts.asMap().entries.map(
              (entry) => (
                entry.key == 0
                    ? 'Primary Phone'
                    : 'Additional Phone ${entry.key}',
                '${entry.value.number} · ${entry.value.type}'
                    '${entry.value.isWhatsApp ? ' · WhatsApp' : ''}',
              ),
            )
          else ...[
            ('Primary Phone', '$phone · $phoneNetwork'),
            ('Secondary Phone', '$secondaryPhone · $secondaryPhoneNetwork'),
            ('Work Phone Numbers', officePhone),
          ],
          ('Email Addresses', email),
          ('Website', website),
          ('Social Media', socialMedia),
        ],
      ),
      _ReviewSection(
        title: 'Address',
        step: 3,
        onEdit: onEdit,
        rows: [
          ('House Number', houseNumber),
          ('Street Name', streetName),
          ('Additional Direction', address),
          ('Ghana Post Address', ghanaPostAddress),
          ('City', town),
          ('District', district),
          ('Region', region),
          ('Country', country),
        ],
      ),
      _ReviewSection(
        title: 'Registration Details',
        step: 1,
        onEdit: onEdit,
        rows: [
          ('GES Registration Number', gesCode),
          ('GES Registration Type', gesRegistrationType),
          if (gesRegistrationTypeOther.isNotEmpty)
            ('Specified GES Type', gesRegistrationTypeOther),
          ('GES Registration Date', gesRegistrationDate),
          ('Business Registration Number', registrationNumber),
          ('Business Registration Type', businessRegistrationType),
          if (businessRegistrationTypeOther.isNotEmpty)
            ('Specified Business Type', businessRegistrationTypeOther),
          ('Business Registration Date', businessRegistrationDate),
          ('GEMIS Code', gemisCode),
          ('Tax ID Number', taxIdNumber),
          ('Registration Number', registrationNumber),
        ],
      ),
      _ReviewSection(
        title: 'Social Welfare Compliance',
        step: 2,
        onEdit: onEdit,
        rows: [
          ('Approval Number', socialWelfareNumber),
          ('Approval Officer Name', socialWelfareOfficer),
          ('Approval Date', socialWelfareDate),
          ('Compliance Status', socialWelfareStatus),
        ],
      ),
      _ReviewSection(
        title: 'Grade Levels',
        step: 6,
        onEdit: onEdit,
        rows: _gradeRows,
      ),
      _ReviewSection(
        title: 'Academic Term Details',
        step: 7,
        onEdit: onEdit,
        rows: _academicTermRows,
        footer: _ReviewEventList(events: events),
      ),
      _ReviewSection(
        title: 'Documents',
        step: 5,
        onEdit: onEdit,
        rows: _documentRows,
        onRowTap: (index) async {
          final file = documents[_schoolDocumentLabels[index]];
          if (file != null) await onViewDocument(file);
        },
      ),
      CheckboxListTile(
        value: confirmed,
        onChanged: (value) => onConfirmed(value ?? false),
        contentPadding: EdgeInsets.zero,
        controlAffinity: ListTileControlAffinity.leading,
        title: const Text(
          'I confirm that all the information provided above is accurate and complete.',
          style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800),
        ),
        subtitle: const Text(
          'Submitting will complete onboarding and apply the appropriate approval status.',
          style: TextStyle(color: AppColors.muted, fontSize: 11),
        ),
      ),
    ],
  );
}

class _ReviewSection extends StatelessWidget {
  const _ReviewSection({
    required this.title,
    required this.step,
    required this.onEdit,
    required this.rows,
    this.onRowTap,
    this.footer,
  });
  final String title;
  final int step;
  final ValueChanged<int> onEdit;
  final List<(String, String)> rows;
  final Future<void> Function(int)? onRowTap;
  final Widget? footer;

  IconData get _icon => switch (step) {
    0 => Icons.school_outlined,
    1 => Icons.badge_outlined,
    2 => Icons.verified_user_outlined,
    3 => Icons.location_on_outlined,
    4 => Icons.contact_phone_outlined,
    5 => Icons.upload_file_outlined,
    6 => Icons.account_tree_outlined,
    7 => Icons.calendar_month_outlined,
    _ => Icons.fact_check_outlined,
  };

  @override
  Widget build(BuildContext context) => Container(
    margin: const EdgeInsets.only(bottom: 14),
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      color: Colors.white,
      border: Border.all(color: AppColors.border),
      borderRadius: BorderRadius.circular(14),
      boxShadow: [
        BoxShadow(
          color: Colors.black.withValues(alpha: .025),
          blurRadius: 18,
          offset: const Offset(0, 8),
        ),
      ],
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Container(
              padding: const EdgeInsets.all(9),
              decoration: BoxDecoration(
                color: AppColors.greenSoft,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(_icon, color: AppColors.green, size: 19),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                title,
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w900,
                ),
              ),
            ),
            OutlinedButton.icon(
              onPressed: () => onEdit(step),
              icon: const Icon(Icons.edit_outlined, size: 15),
              label: const Text('Edit'),
            ),
          ],
        ),
        const SizedBox(height: 12),
        const Divider(height: 1, color: AppColors.border),
        const SizedBox(height: 12),
        ...rows.asMap().entries.map((entry) {
          final row = entry.value;
          return _ReviewRow(
            label: row.$1,
            value: row.$2,
            onTap: onRowTap == null ? null : () => onRowTap!(entry.key),
          );
        }),
        if (footer != null) ...[const SizedBox(height: 4), footer!],
      ],
    ),
  );
}

class _ReviewEventList extends StatelessWidget {
  const _ReviewEventList({required this.events});

  final List<_CalendarEvent> events;

  String _date(DateTime? value) =>
      value == null ? 'Date not provided' : _previewDate(value);

  String _name(_CalendarEvent event) =>
      event.type == 'Other' && event.otherName.trim().isNotEmpty
      ? event.otherName.trim()
      : event.type;

  String _time(String value) =>
      value.length >= 5 ? value.substring(0, 5) : value;

  @override
  Widget build(BuildContext context) {
    if (events.isEmpty) {
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: AppColors.background,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: AppColors.border),
        ),
        child: const Text(
          'No events added for this term.',
          style: TextStyle(color: AppColors.muted, fontSize: 12),
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'TERM EVENTS',
          style: TextStyle(
            color: AppColors.muted,
            fontSize: 10,
            fontWeight: FontWeight.w900,
            letterSpacing: .7,
          ),
        ),
        const SizedBox(height: 8),
        ...events.map(
          (event) => Container(
            width: double.infinity,
            margin: const EdgeInsets.only(bottom: 9),
            padding: const EdgeInsets.all(13),
            decoration: BoxDecoration(
              color: AppColors.background,
              borderRadius: BorderRadius.circular(11),
              border: Border.all(color: AppColors.border),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: AppColors.greenSoft,
                    borderRadius: BorderRadius.circular(9),
                  ),
                  child: const Icon(
                    Icons.event_outlined,
                    color: AppColors.green,
                    size: 17,
                  ),
                ),
                const SizedBox(width: 11),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            _name(event),
                            style: const TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                          _EventReviewBadge(
                            label: event.type,
                            color: AppColors.green,
                          ),
                          _EventReviewBadge(
                            label: event.isSchoolDay == null
                                ? 'Attendance not answered'
                                : event.isSchoolDay!
                                ? 'School day'
                                : 'No school',
                            color: event.isSchoolDay == null
                                ? AppColors.muted
                                : event.isSchoolDay!
                                ? AppColors.green
                                : AppColors.amber,
                          ),
                        ],
                      ),
                      if (event.description.trim().isNotEmpty) ...[
                        const SizedBox(height: 5),
                        Text(
                          event.description.trim(),
                          style: const TextStyle(
                            color: AppColors.muted,
                            fontSize: 11.5,
                            height: 1.35,
                          ),
                        ),
                      ],
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 14,
                        runSpacing: 5,
                        children: [
                          _EventReviewMeta(
                            icon: Icons.date_range_outlined,
                            text:
                                '${_date(event.startDate)} to ${_date(event.endDate)}',
                          ),
                          _EventReviewMeta(
                            icon: Icons.schedule_outlined,
                            text:
                                '${_time(event.startTime)} to ${_time(event.endTime)}',
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _EventReviewBadge extends StatelessWidget {
  const _EventReviewBadge({required this.label, required this.color});
  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
    decoration: BoxDecoration(
      color: color.withValues(alpha: .1),
      borderRadius: BorderRadius.circular(999),
    ),
    child: Text(
      label,
      style: TextStyle(
        color: color,
        fontSize: 9.5,
        fontWeight: FontWeight.w900,
      ),
    ),
  );
}

class _EventReviewMeta extends StatelessWidget {
  const _EventReviewMeta({required this.icon, required this.text});
  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Icon(icon, size: 13, color: AppColors.muted),
      const SizedBox(width: 4),
      Text(
        text,
        style: const TextStyle(
          color: AppColors.muted,
          fontSize: 10.5,
          fontWeight: FontWeight.w700,
        ),
      ),
    ],
  );
}

String _previewDate(DateTime value) {
  const months = [
    'January',
    'February',
    'March',
    'April',
    'May',
    'June',
    'July',
    'August',
    'September',
    'October',
    'November',
    'December',
  ];
  final day = value.day;
  final suffix = day >= 11 && day <= 13
      ? 'th'
      : switch (day % 10) {
          1 => 'st',
          2 => 'nd',
          3 => 'rd',
          _ => 'th',
        };
  return '$day$suffix ${months[value.month - 1]} ${value.year}';
}

class _ReviewRow extends StatefulWidget {
  const _ReviewRow({required this.label, required this.value, this.onTap});
  final String label;
  final String value;
  final Future<void> Function()? onTap;

  @override
  State<_ReviewRow> createState() => _ReviewRowState();
}

class _ReviewRowState extends State<_ReviewRow> {
  bool _opening = false;

  Future<void> _open() async {
    if (_opening || widget.onTap == null) return;
    setState(() => _opening = true);
    try {
      await widget.onTap!();
    } finally {
      if (mounted) setState(() => _opening = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cleanValue = widget.value.trim().isEmpty
        ? 'Not provided'
        : widget.value.trim();
    return Padding(
      padding: const EdgeInsets.only(bottom: 9),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final compact = constraints.maxWidth < 520;
          final labelWidget = Text(
            widget.label,
            style: const TextStyle(
              color: AppColors.muted,
              fontSize: 11,
              fontWeight: FontWeight.w800,
              letterSpacing: .1,
            ),
          );
          final valueText = Text(
            cleanValue,
            style: TextStyle(
              color: widget.onTap != null
                  ? AppColors.green
                  : cleanValue == 'Not provided'
                  ? AppColors.muted
                  : AppColors.text,
              fontSize: 12,
              fontWeight: FontWeight.w700,
              height: 1.35,
            ),
          );
          final Widget valueWidget = widget.onTap == null
              ? valueText
              : InkWell(
                  onTap: _opening ? null : _open,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Flexible(child: valueText),
                      const SizedBox(width: 5),
                      if (_opening)
                        const SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(
                            strokeWidth: 1.8,
                            color: AppColors.green,
                          ),
                        )
                      else
                        const Icon(
                          Icons.open_in_new_rounded,
                          size: 14,
                          color: AppColors.green,
                        ),
                    ],
                  ),
                );
          if (compact) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [labelWidget, const SizedBox(height: 2), valueWidget],
            );
          }
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(width: 210, child: labelWidget),
              Expanded(child: valueWidget),
            ],
          );
        },
      ),
    );
  }
}

typedef _CalendarChanged =
    void Function({
      required String academicYear,
      required String academicTerm,
      required String description,
      required DateTime? startDate,
      required DateTime? endDate,
      required List<_CalendarEvent> events,
    });

class _CalendarEvent {
  _CalendarEvent({
    required this.type,
    this.otherName = '',
    this.description = '',
    this.startDate,
    this.endDate,
    this.startTime = '00:00:00',
    this.endTime = '23:59:59',
    this.isSchoolDay,
    this.isDraft = false,
  });
  final String type;
  final String otherName;
  final String description;
  final DateTime? startDate;
  final DateTime? endDate;
  final String startTime;
  final String endTime;
  final bool? isSchoolDay;
  final bool isDraft;
  String get shortStart =>
      '${startDate!.day}-${startDate!.month}-${startDate!.year}';
  String get shortEnd => '${endDate!.day}-${endDate!.month}-${endDate!.year}';
  bool get isComplete {
    if (type.trim().isEmpty) return false;
    if (type == 'Other' && otherName.trim().isEmpty) return false;
    return startDate != null && endDate != null && isSchoolDay != null;
  }

  _CalendarEvent copy({
    String? type,
    String? otherName,
    String? description,
    DateTime? startDate,
    DateTime? endDate,
    String? startTime,
    String? endTime,
    bool? isSchoolDay,
    bool clearSchoolDay = false,
    bool? isDraft,
  }) => _CalendarEvent(
    type: type ?? this.type,
    otherName: otherName ?? this.otherName,
    description: description ?? this.description,
    startDate: startDate ?? this.startDate,
    endDate: endDate ?? this.endDate,
    startTime: startTime ?? this.startTime,
    endTime: endTime ?? this.endTime,
    isSchoolDay: clearSchoolDay ? null : isSchoolDay ?? this.isSchoolDay,
    isDraft: isDraft ?? this.isDraft,
  );
}

class _UploadTile extends StatefulWidget {
  const _UploadTile({
    required this.label,
    required this.requiredDocument,
    required this.file,
    required this.onView,
    required this.onChanged,
  });
  final String label;
  final bool requiredDocument;
  final PlatformFile? file;
  final Future<void> Function(PlatformFile) onView;
  final ValueChanged<PlatformFile?> onChanged;

  @override
  State<_UploadTile> createState() => _UploadTileState();
}

class _UploadTileState extends State<_UploadTile> {
  String? _error;
  bool _viewing = false;

  Future<void> _viewFile() async {
    final file = widget.file;
    if (file == null || _viewing) return;
    setState(() => _viewing = true);
    try {
      await widget.onView(file);
    } finally {
      if (mounted) setState(() => _viewing = false);
    }
  }

  Future<void> _pickFile() async {
    setState(() => _error = null);
    final result = await FilePicker.pickFiles(
      allowMultiple: false,
      type: FileType.custom,
      allowedExtensions: const ['pdf', 'jpg', 'jpeg', 'png', 'doc', 'docx'],
      withData: true,
    );
    if (result == null || result.files.isEmpty) return;
    final file = result.files.single;
    final sizeMb = file.size / (1024 * 1024);
    if (sizeMb > 10) {
      setState(() => _error = 'File must be 10MB or smaller.');
      return;
    }
    widget.onChanged(file);
  }

  String _formatSize(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        border: Border.all(color: AppColors.border),
        borderRadius: BorderRadius.circular(9),
      ),
      child: Row(
        children: [
          const Icon(Icons.upload_file_outlined, color: AppColors.green),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        widget.label,
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                    ),
                    if (widget.requiredDocument)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: AppColors.amber.withValues(alpha: .12),
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: const Text(
                          'Required',
                          style: TextStyle(
                            color: AppColors.amber,
                            fontSize: 10,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 3),
                if (widget.file == null)
                  Text(
                    'PDF, image, Word document · max 10MB',
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: _error == null ? AppColors.muted : AppColors.red,
                      fontSize: 11,
                    ),
                  )
                else
                  InkWell(
                    onTap: _viewing ? null : _viewFile,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Flexible(
                          child: Text(
                            '${widget.file!.name} · ${_formatSize(widget.file!.size)}',
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: AppColors.green,
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        const SizedBox(width: 5),
                        if (_viewing)
                          const SizedBox(
                            width: 13,
                            height: 13,
                            child: CircularProgressIndicator(
                              strokeWidth: 1.7,
                              color: AppColors.green,
                            ),
                          )
                        else
                          const Icon(
                            Icons.open_in_new_rounded,
                            size: 13,
                            color: AppColors.green,
                          ),
                      ],
                    ),
                  ),
                if (_error != null) ...[
                  const SizedBox(height: 3),
                  Text(
                    _error!,
                    style: const TextStyle(
                      color: AppColors.red,
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: 10),
          if (widget.file != null)
            IconButton(
              tooltip: 'Remove file',
              onPressed: _viewing
                  ? null
                  : () {
                      setState(() => _error = null);
                      widget.onChanged(null);
                    },
              icon: const Icon(Icons.close_rounded, color: AppColors.muted),
            ),
          OutlinedButton(
            onPressed: _viewing ? null : _pickFile,
            child: const Text('Choose file'),
          ),
        ],
      ),
    );
  }
}

class _SetupStep {
  const _SetupStep(this.title, this.description, this.icon);
  final String title;
  final String description;
  final IconData icon;
}

bool _isOtherRegistrationType(
  String label,
  Map<String, int> ids,
  int otherId,
) => ids[label] == otherId || label.trim().toLowerCase() == 'other';
