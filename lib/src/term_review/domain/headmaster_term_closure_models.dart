class TermClosureItem {
  const TermClosureItem({
    required this.key,
    required this.label,
    required this.status,
    required this.severity,
    required this.detail,
    this.resolution,
    this.canConfirmNoFinanceActivity = true,
  });
  final String key, label, status, severity, detail;
  final String? resolution;
  final bool canConfirmNoFinanceActivity;
  bool get noFinanceActivity => ready && resolution == 'NO_FINANCE_ACTIVITY';
  bool get ready => status == 'READY';
  bool get warning => severity == 'WARNING' && !ready;
}

class HeadmasterTermClosure {
  const HeadmasterTermClosure({
    required this.termId,
    required this.status,
    required this.termClosed,
    required this.readyToClose,
    required this.items,
    required this.acknowledgements,
    required this.facilities,
    required this.summary,
    this.transitionPreview = const {},
    this.transition = const {},
  });
  final int termId;
  final String status;
  final bool termClosed, readyToClose;
  final List<TermClosureItem> items;
  final Map<String, String> acknowledgements;
  final Map<String, dynamic> facilities, summary;
  final Map<String, dynamic> transitionPreview, transition;
}

class HeadmasterTermClosureInput {
  const HeadmasterTermClosureInput({
    required this.actorUserId,
    required this.acknowledgements,
    required this.facilities,
    this.confirmation,
    this.termId,
    this.submitInspection = false,
  });
  final int? actorUserId;
  final Map<String, String> acknowledgements;
  final Map<String, dynamic> facilities;
  final String? confirmation;
  final int? termId;
  final bool submitInspection;
}

abstract class HeadmasterTermClosureRepository {
  Future<HeadmasterTermClosure> get(String schoolId);
  Future<HeadmasterTermClosure> saveDraft(
    String schoolId,
    HeadmasterTermClosureInput input,
  );
  Future<HeadmasterTermClosure> close(
    String schoolId,
    HeadmasterTermClosureInput input,
  );
  Future<List<int>> downloadReport(String schoolId);
}

abstract interface class NextTermPlacementRepository
    implements HeadmasterTermClosureRepository {
  Future<int> savePlacementDraft(
    String schoolId,
    int termId,
    int? nextTermId,
    int version,
    Map<String, int> sections,
  );
  Future<Map<String, dynamic>> placements(
    String schoolId,
    int closedTermId,
    int? nextTermId,
  );
  Future<Map<String, dynamic>> beginNextTerm(
    String schoolId,
    int closedTermId,
    int nextTermId, {
    Map<String, int>? sections,
    int? draftVersion,
  });
}
