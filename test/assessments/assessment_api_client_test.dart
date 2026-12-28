import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:school_management_app/src/assessments/data/assessment_api_client.dart';

void main() {
  group('AssessmentApiClient curriculum lookup', () {
    test('flattens strands and substrands into indicators', () async {
      late Uri requestedUri;
      final client = MockClient((request) async {
        requestedUri = request.url;
        expect(request.headers['Authorization'], 'Bearer test-token');
        return http.Response('''
          {
            "grade": "Grade 5",
            "subject": "Mathematics",
            "strands": [{
              "name": "Number",
              "substrands": [{
                "name": "Algebra",
                "indicators": [{
                  "id": 12,
                  "code": "B5.1.2.1",
                  "description": "Represent unknown numbers."
                }]
              }]
            }]
          }
          ''', 200);
      });
      final api = AssessmentApiClient(
        accessToken: 'test-token',
        client: client,
      );

      final result = await api.getCurriculumIndicators(
        grade: 'Grade 5',
        subject: 'Mathematics',
      );

      expect(
        requestedUri.path,
        endsWith('/api/sba-new/curriculum/Grade%205/Mathematics'),
      );
      expect(result, hasLength(1));
      expect(result.single.id, 12);
      expect(result.single.code, 'B5.1.2.1');
      expect(result.single.strand, 'Number');
      expect(result.single.substrand, 'Algebra');
    });

    test('surfaces the backend message when lookup fails', () async {
      final api = AssessmentApiClient(
        accessToken: 'test-token',
        client: MockClient(
          (_) async => http.Response(
            '{"message":"No curriculum configured for this subject"}',
            404,
          ),
        ),
      );

      expect(
        () => api.getCurriculumIndicators(
          grade: 'Grade 5',
          subject: 'Mathematics',
        ),
        throwsA(
          isA<AssessmentApiException>().having(
            (error) => error.message,
            'message',
            'No curriculum configured for this subject',
          ),
        ),
      );
    });
  });

  group('AssessmentApiClient assessment form', () {
    test('loads streams, configured subjects, and academic context', () async {
      final api = AssessmentApiClient(
        accessToken: 'test-token',
        client: MockClient((request) async {
          if (request.url.path.endsWith('/all-streams')) {
            return http.Response(
              '{"success":true,"data":[{"id":7,"name":"A","gradeLevelId":5,"gradeLevelName":"Grade 5","studentCount":31},{"id":8,"name":"B","gradeLevelId":5,"gradeLevelName":"Grade 5","isActive":false}]}',
              200,
            );
          }
          if (request.url.path.endsWith('/subjects')) {
            return http.Response(
              '[{"id":12,"gradeLevelId":5,"subjectName":"Mathematics","isActive":true}]',
              200,
            );
          }
          if (request.url.path.endsWith('/api/grade-levels/school/SCHOOL-1')) {
            return http.Response(
              '[{"gradeLevelId":5,"gradeLevelName":"Grade 5","status":"ACTIVE"},{"gradeLevelId":6,"gradeLevelName":"Grade 6","status":"ACTIVE"}]',
              200,
            );
          }
          return http.Response(
            '{"academicYear":{"id":2,"name":"2026-2027"},"academicTerm":{"id":4,"name":"Second Term","closed":false,"teachingStartDate":"2026-05-07"}}',
            200,
          );
        }),
      );

      final setup = await api.getFormSetup('SCHOOL-1');

      expect(setup.streams.single.label, 'Grade 5 - A');
      expect(setup.gradeLevels.map((grade) => grade.name), [
        'Grade 5',
        'Grade 6',
      ]);
      expect(setup.subjects.single.name, 'Mathematics');
      expect(setup.academicYearId, 2);
      expect(setup.termSequence, 2);
      expect(setup.termClosed, isFalse);
      expect(setup.teachingStartDate, DateTime(2026, 5, 7));
    });

    test('posts the assessment payload to the school endpoint', () async {
      late http.Request request;
      final api = AssessmentApiClient(
        accessToken: 'test-token',
        client: MockClient((value) async {
          request = value;
          return http.Response(
            '{"success":true,"assessmentId":"ASM-100","assessment":{"assessmentId":"ASM-100"}}',
            201,
          );
        }),
      );

      final result = await api.createAssessment(
        customSchoolId: 'SCHOOL-1',
        body: {
          'streamId': 7,
          'schoolSubjectId': 12,
          'type': 'CAT1',
          'title': 'Fractions',
          'date': '2026-07-29',
          'maxScore': 10,
          'term': 2,
          'academicYearId': 2,
          'curriculumIndicatorCodes': ['B5.1.2.1'],
        },
      );

      expect(request.method, 'POST');
      expect(
        request.url.path,
        endsWith('/api/sba-new/schools/SCHOOL-1/assessments'),
      );
      expect(request.body, contains('"schoolSubjectId":12'));
      expect(result['assessmentId'], 'ASM-100');
    });

    test(
      'loads every assessment page for the selected stream and term',
      () async {
        final api = AssessmentApiClient(
          accessToken: 'test-token',
          client: MockClient((request) async {
            final query = request.url.queryParameters;
            expect(query['streamId'], '7');
            expect(query['term'], '2');
            expect(query['academicYearId'], '3');
            return http.Response(
              '{"assessments":[{"assessmentId":"ASM-${query['page']}"}],"totalPages":2}',
              200,
            );
          }),
        );
        final records = await api.getAssessments(
          customSchoolId: 'SCHOOL-1',
          streamId: 7,
          term: 2,
          academicYearId: 3,
        );
        expect(records.map((item) => item['assessmentId']), ['ASM-0', 'ASM-1']);
      },
    );

    test('loads and deletes persisted assessments', () async {
      final requests = <http.Request>[];
      final api = AssessmentApiClient(
        accessToken: 'test-token',
        client: MockClient((request) async {
          requests.add(request);
          if (request.method == 'DELETE') return http.Response('', 204);
          return http.Response(
            '{"assessments":[{"assessmentId":"ASM-100","title":"Fractions"}],"totalCount":1}',
            200,
          );
        }),
      );

      final assessments = await api.getAssessments(
        customSchoolId: 'SCHOOL-1',
        streamId: 7,
        term: 2,
        academicYearId: 3,
      );
      await api.deleteAssessment(
        customSchoolId: 'SCHOOL-1',
        assessmentId: 'ASM-100',
      );

      expect(assessments.single['assessmentId'], 'ASM-100');
      expect(requests.first.url.queryParameters['streamId'], '7');
      expect(requests.first.url.queryParameters['term'], '2');
      expect(requests.last.method, 'DELETE');
      expect(requests.last.url.path, endsWith('/assessments/ASM-100'));
    });

    test('updates assessment metadata and curriculum selections', () async {
      late http.Request request;
      final api = AssessmentApiClient(
        accessToken: 'test-token',
        client: MockClient((value) async {
          request = value;
          return http.Response(
            '{"assessmentId":"ASM-100","title":"Fractions revised","description":"Updated notes","isOfficialSBA":true}',
            200,
          );
        }),
      );

      final result = await api.updateAssessment(
        customSchoolId: 'SCHOOL-1',
        assessmentId: 'ASM-100',
        body: {
          'title': 'Fractions revised',
          'type': 'CAT1',
          'date': '2026-07-30',
          'maxScore': 10,
          'term': 2,
          'description': 'Updated notes',
          'isOfficialSBA': true,
          'curriculumIndicatorCodes': ['B5.1.2.1'],
        },
      );

      expect(request.method, 'PUT');
      expect(request.url.path, endsWith('/assessments/ASM-100'));
      expect(request.body, contains('"description":"Updated notes"'));
      expect(request.body, contains('"isOfficialSBA":true'));
      expect(result['title'], 'Fractions revised');
    });

    test('loads GES report readiness for a stream', () async {
      late http.Request request;
      final api = AssessmentApiClient(
        accessToken: 'test-token',
        client: MockClient((value) async {
          request = value;
          return http.Response(
            '{"streamId":7,"totalStudents":2,"overallStatus":{"studentsReadyForReport":1,"studentsNotReady":1},"studentReadinessDetails":[]}',
            200,
          );
        }),
      );

      final readiness = await api.getStreamReportReadiness(
        customSchoolId: 'SCHOOL-1',
        streamId: 7,
        term: 2,
        academicYearId: 3,
      );

      expect(request.url.path, endsWith('/api/grades/stream/7/readiness'));
      expect(request.url.queryParameters['term'], '2');
      expect(request.headers['X-School-ID'], 'SCHOOL-1');
      expect(readiness['totalStudents'], 2);
    });

    test('loads the active backend grading scale by grade level', () async {
      late http.Request request;
      final api = AssessmentApiClient(
        accessToken: 'test-token',
        client: MockClient((value) async {
          request = value;
          return http.Response(
            '{"gradeLevelId":3,"gradeLevelName":"Basic 1","items":[{"grade":"HP","minPercentage":80,"maxPercentage":100,"descriptor":"Highly Proficient","displayOrder":1},{"grade":"P","minPercentage":66,"maxPercentage":79.99,"descriptor":"Proficient","displayOrder":2}]}',
            200,
          );
        }),
      );

      final scale = await api.getActiveGradingScale(gradeLevelId: 3);

      expect(request.url.path, endsWith('/api/grading-scales/active'));
      expect(request.url.queryParameters['gradeLevelId'], '3');
      expect(scale.gradeLevelName, 'Basic 1');
      expect(scale.items.map((item) => item.grade), ['HP', 'P']);
      expect(scale.items.last.minPercentage, 66);
    });

    test('loads grades and generates selected student reports', () async {
      final requests = <http.Request>[];
      final api = AssessmentApiClient(
        accessToken: 'test-token',
        client: MockClient((request) async {
          requests.add(request);
          if (request.method == 'POST') {
            return http.Response(
              '{"generationResults":{"reportsGenerated":1,"reportsNotGenerated":0}}',
              200,
            );
          }
          return http.Response(
            '[{"customStudentId":"STU-1","percentage":84,"grade":"HP"}]',
            200,
          );
        }),
      );

      final grades = await api.getStreamGrades(
        customSchoolId: 'SCHOOL-1',
        streamId: 7,
        term: 2,
        academicYearId: 3,
      );
      await api.generateStreamReports(
        customSchoolId: 'SCHOOL-1',
        streamId: 7,
        term: 2,
        academicYearId: 3,
        generatedBy: 'teacher-1',
        customStudentIds: const ['STU-1'],
        vacationOverrideReason: 'Vacation report preparation',
      );

      expect(grades.single['percentage'], 84);
      expect(requests.first.url.path, endsWith('/all-subjects'));
      expect(requests.last.url.path, endsWith('/stream/generate-reports'));
      expect(requests.last.headers['X-School-ID'], 'SCHOOL-1');
      expect(requests.last.body, contains('"customStudentIds":["STU-1"]'));
      expect(
        requests.last.body,
        contains('"vacationOverrideReason":"Vacation report preparation"'),
      );
    });

    test('loads and saves report-card remarks', () async {
      final requests = <http.Request>[];
      final api = AssessmentApiClient(
        accessToken: 'test-token',
        client: MockClient((request) async {
          requests.add(request);
          if (request.method == 'POST') {
            return http.Response(
              '{"customStudentId":"STU-1","ignoreHeadTeacherRemarks":true}',
              200,
            );
          }
          return http.Response(
            '[{"customStudentId":"STU-1","classTeacherRemarks":"Good progress","promotedTo":"Grade 6"}]',
            200,
          );
        }),
      );

      final rows = await api.getReportCardRemarks(
        customSchoolId: 'SCHOOL-1',
        termId: 4,
      );
      await api.saveReportCardRemarks(
        submittedBy: 'teacher-1',
        body: {
          'customStudentId': 'STU-1',
          'customSchoolId': 'SCHOOL-1',
          'termId': 4,
          'ignoreHeadTeacherRemarks': true,
        },
      );

      expect(rows.single['promotedTo'], 'Grade 6');
      expect(requests.first.url.path, endsWith('/school/SCHOOL-1/term/4'));
      expect(requests.last.method, 'POST');
      expect(requests.last.url.queryParameters['submittedBy'], 'teacher-1');
      expect(requests.last.body, contains('"ignoreHeadTeacherRemarks":true'));
    });

    test('submits a named-approver report-source correction', () async {
      late http.Request request;
      final api = AssessmentApiClient(
        accessToken: 'test-token',
        client: MockClient((value) async {
          request = value;
          return http.Response(
            '{"id":41,"status":"PENDING","correctionType":"PROGRESSION"}',
            200,
          );
        }),
      );

      final result = await api.requestReportSourceCorrection(
        customSchoolId: 'SCHOOL-1',
        studentId: 'STU/1',
        termId: 7,
        correctionType: 'PROGRESSION',
        proposedValue: 'Basic 2',
        reason: 'Approved progression record was corrected.',
        assignedApprover: 'adjoa@example.com',
      );

      expect(request.method, 'POST');
      expect(
        request.url.path,
        endsWith('/report-corrections/schools/SCHOOL-1/source-requests'),
      );
      expect(request.body, contains('"customStudentId":"STU/1"'));
      expect(request.body, contains('"correctionType":"PROGRESSION"'));
      expect(request.body, contains('"assignedApprover":"adjoa@example.com"'));
      expect(result['status'], 'PENDING');
    });

    test(
      'publishes a report card through the guarded lifecycle endpoint',
      () async {
        late http.Request request;
        final api = AssessmentApiClient(
          accessToken: 'test-token',
          client: MockClient((value) async {
            request = value;
            return http.Response(
              '{"customStudentId":"STU-1","reportStatus":"PUBLISHED"}',
              200,
            );
          }),
        );

        final result = await api.publishStudentReportCard(
          customSchoolId: 'SCHOOL-1',
          customStudentId: 'STU-1',
          termId: 4,
          term: 2,
          academicYearId: 3,
          publishedBy: 'head-teacher-1',
        );

        expect(request.method, 'POST');
        expect(request.url.path, endsWith('/student/STU-1/publish'));
        expect(request.url.queryParameters['termId'], '4');
        expect(result['reportStatus'], 'PUBLISHED');
      },
    );

    test('downloads the authenticated physical report-card PDF', () async {
      late http.Request request;
      final api = AssessmentApiClient(
        accessToken: 'test-token',
        client: MockClient((value) async {
          request = value;
          return http.Response.bytes(
            const [0x25, 0x50, 0x44, 0x46],
            200,
            headers: {'content-type': 'application/pdf'},
          );
        }),
      );

      final bytes = await api.getStudentReportCardPdf(
        customSchoolId: 'SCHOOL-1',
        customStudentId: 'STU-1',
        termId: 4,
        academicYearId: 3,
        download: true,
      );

      expect(request.url.path, endsWith('/student/STU-1/pdf'));
      expect(request.url.queryParameters['download'], 'true');
      expect(request.headers['Accept'], 'application/pdf');
      expect(bytes, const [0x25, 0x50, 0x44, 0x46]);
    });

    test('loads physical report print-package options', () async {
      late http.Request request;
      final api = AssessmentApiClient(
        accessToken: 'test-token',
        client: MockClient((value) async {
          request = value;
          return http.Response('''
            {
              "totalStudents": 3,
              "readyReports": 2,
              "excludedReports": 1,
              "householdCount": 1,
              "classCount": 1,
              "unassignedHouseholdCount": 0,
              "students": [
                {
                  "customStudentId": "STU-1",
                  "studentName": "Ama Mensah",
                  "gradeLevelId": 31,
                  "gradeLevelName": "JHS 3",
                  "streamId": 9,
                  "className": "JHS 3 - Section 2",
                  "householdId": 4,
                  "householdName": "Mensah Household",
                  "ready": true,
                  "readinessLabel": "Ready"
                }
              ]
            }
          ''', 200);
        }),
      );

      final result = await api.getReportPrintPackageOptions(
        customSchoolId: 'SCHOOL-1',
        termId: 7,
        academicYearId: 3,
      );

      expect(request.url.path, endsWith('/report-cards/print-package/options'));
      expect(result.readyReports, 2);
      expect(result.excludedReports, 1);
      expect(result.students.single.householdName, 'Mensah Household');
      expect(result.students.single.ready, isTrue);
    });

    test('prepares one combined physical report PDF', () async {
      late http.Request request;
      final api = AssessmentApiClient(
        accessToken: 'test-token',
        client: MockClient((value) async {
          request = value;
          return http.Response.bytes(
            const [0x25, 0x50, 0x44, 0x46],
            200,
            headers: {'content-type': 'application/pdf'},
          );
        }),
      );

      final bytes = await api.prepareReportPrintPackage(
        customSchoolId: 'SCHOOL-1',
        termId: 7,
        academicYearId: 3,
        scope: 'SELECTED_CLASSES',
        organization: 'HOUSEHOLD',
        includeHouseholdCoverSheet: true,
        streamIds: const [9, 10],
      );

      expect(request.method, 'POST');
      expect(request.url.path, endsWith('/report-cards/print-package/pdf'));
      expect(request.headers['Accept'], 'application/pdf');
      expect(request.body, contains('"scope":"SELECTED_CLASSES"'));
      expect(request.body, contains('"organization":"HOUSEHOLD"'));
      expect(request.body, contains('"readyOnly":true'));
      expect(request.body, contains('"streamIds":[9,10]'));
      expect(bytes, const [0x25, 0x50, 0x44, 0x46]);
    });

    test('loads the roster and saves a partial score sheet', () async {
      final requests = <http.Request>[];
      final api = AssessmentApiClient(
        accessToken: 'test-token',
        client: MockClient((request) async {
          requests.add(request);
          if (request.method == 'PUT') {
            return http.Response(
              '{"success":true,"assessmentId":"ASM-100","scoresEntered":1,"totalStudents":2,"completionStatus":"IN_PROGRESS"}',
              200,
            );
          }
          return http.Response('''
            {
              "assessment":{"assessmentId":"ASM-100","maxScore":10},
              "scores":[
                {"studentId":"STU-1","firstName":"Ama","lastName":"Boateng","score":8.5,"maxScore":10,"percentage":85,"status":"SUBMITTED","remarks":"Good work","reportGenerated":true,"reportPublished":true,"correctionStatus":"PENDING","proposedScore":9.5},
                {"studentId":"STU-2","firstName":"Kojo","lastName":"Owusu","score":null,"maxScore":10}
              ]
            }
            ''', 200);
        }),
      );

      final sheet = await api.getScoreSheet(
        customSchoolId: 'SCHOOL-1',
        assessmentId: 'ASM-100',
      );
      final saved = await api.saveScoreSheet(
        customSchoolId: 'SCHOOL-1',
        assessmentId: 'ASM-100',
        submittedBy: 'teacher-1',
        scores: [
          {
            'studentId': 'STU-2',
            'score': 7,
            'maxScore': 10,
            'remarks': 'Improving',
          },
        ],
      );

      expect(sheet.students, hasLength(2));
      expect(sheet.students.first.name, 'Ama Boateng');
      expect(sheet.students.first.score, 8.5);
      expect(sheet.students.first.reportGenerated, isTrue);
      expect(sheet.students.first.reportPublished, isTrue);
      expect(sheet.students.first.correctionStatus, 'PENDING');
      expect(sheet.students.first.proposedScore, 9.5);
      expect(requests.last.method, 'PUT');
      expect(requests.last.body, contains('"submittedBy":"teacher-1"'));
      expect(requests.last.body, contains('"studentId":"STU-2"'));
      expect(saved['completionStatus'], 'IN_PROGRESS');
    });

    test('resets a persisted student score', () async {
      late http.Request request;
      final api = AssessmentApiClient(
        accessToken: 'test-token',
        client: MockClient((value) async {
          request = value;
          return http.Response(
            '{"success":true,"scoresEntered":0,"completionStatus":"NOT_STARTED"}',
            200,
          );
        }),
      );

      final result = await api.resetStudentScore(
        customSchoolId: 'SCHOOL-1',
        assessmentId: 'ASM-100',
        studentId: 'STU-1',
      );

      expect(request.method, 'DELETE');
      expect(request.url.path, endsWith('/assessments/ASM-100/scores/STU-1'));
      expect(result['completionStatus'], 'NOT_STARTED');
    });

    test('creates evaluations when the student has none', () async {
      final requests = <http.Request>[];
      final api = AssessmentApiClient(
        accessToken: 'test-token',
        client: MockClient((request) async {
          requests.add(request);
          if (request.method == 'GET') return http.Response('[]', 200);
          return http.Response('{"success":true}', 201);
        }),
      );

      await api.saveStudentEvaluations(
        customSchoolId: 'SCHOOL-1',
        customStudentId: 'STU-1',
        termId: 4,
        evaluatedBy: 'teacher-1',
        evaluations: [
          {
            'criterion': 'HOMEWORK',
            'score': 8,
            'teacherComments': 'Consistent',
            'overallComment': 'Good progress',
          },
        ],
      );

      expect(requests, hasLength(2));
      expect(requests.last.method, 'POST');
      expect(requests.last.url.path, endsWith('/api/student-evaluations'));
      expect(requests.last.url.queryParameters['evaluatedBy'], 'teacher-1');
      expect(requests.last.body, contains('"customStudentId":"STU-1"'));
      expect(requests.last.body, contains('"overallComment":"Good progress"'));
    });

    test('updates evaluations when the student already has entries', () async {
      final requests = <http.Request>[];
      final api = AssessmentApiClient(
        accessToken: 'test-token',
        client: MockClient((request) async {
          requests.add(request);
          if (request.method == 'GET') {
            return http.Response('[{"criterion":"HOMEWORK","score":5}]', 200);
          }
          return http.Response('{"success":true}', 200);
        }),
      );

      await api.saveStudentEvaluations(
        customSchoolId: 'SCHOOL-1',
        customStudentId: 'STU-1',
        termId: 4,
        evaluatedBy: 'teacher-1',
        evaluations: [
          {'criterion': 'HOMEWORK', 'score': 9},
        ],
      );

      expect(requests.last.method, 'PUT');
      expect(
        requests.last.url.path,
        endsWith('/api/student-evaluations/STU-1'),
      );
      expect(requests.last.body, contains('"score":9'));
    });
  });

  group('AssessmentApiClient term evaluations', () {
    test(
      'updates evaluation records from the current teaching setup',
      () async {
        late http.Request request;
        final api = AssessmentApiClient(
          accessToken: 'test-token',
          client: MockClient((value) async {
            request = value;
            return http.Response('{"assignmentsCreated":1}', 200);
          }),
        );

        final result = await api.syncTermEvaluations(
          schoolId: 'SCHOOL-1',
          termId: 7,
        );

        expect(request.method, 'POST');
        expect(request.url.path, endsWith('/term-evaluations/sync'));
        expect(request.url.queryParameters['customSchoolId'], 'SCHOOL-1');
        expect(request.url.queryParameters['termId'], '7');
        expect(result['assignmentsCreated'], 1);
      },
    );

    test('loads an assignment with its saved student ratings', () async {
      late http.Request request;
      final api = AssessmentApiClient(
        accessToken: 'test-token',
        client: MockClient((value) async {
          request = value;
          return http.Response(
            '{"id":14,"staffId":"T-1","students":[{"id":"STU-1","name":"Ama Mensah"}],"ratings":{"STU-1":{"ATTENTIVENESS":"Good"}}}',
            200,
          );
        }),
      );

      final result = await api.getTermEvaluationAssignment(
        assignmentId: 14,
        schoolId: 'SCHOOL-1',
      );

      expect(request.method, 'GET');
      expect(request.url.path, endsWith('/term-evaluations/assignments/14'));
      expect(request.url.queryParameters['customSchoolId'], 'SCHOOL-1');
      expect((result['ratings'] as Map)['STU-1']['ATTENTIVENESS'], 'Good');
    });

    test(
      'saves a per-student draft without filling omitted criteria',
      () async {
        late http.Request request;
        final api = AssessmentApiClient(
          accessToken: 'test-token',
          client: MockClient((value) async {
            request = value;
            return http.Response('', 204);
          }),
        );

        await api.saveTermEvaluationAssignment(
          assignmentId: 14,
          schoolId: 'SCHOOL-1',
          staffId: 'T-1',
          students: [
            {
              'customStudentId': 'STU-1',
              'ratings': [
                {'criterion': 'ATTENTIVENESS', 'rating': 'Not observed'},
              ],
            },
          ],
        );

        expect(request.method, 'PUT');
        expect(request.url.queryParameters['staffId'], 'T-1');
        expect(request.body, contains('"customStudentId":"STU-1"'));
        expect(request.body, contains('"rating":"Not observed"'));
        expect(request.body, isNot(contains('HOMEWORK_HABITS')));
      },
    );

    test('clears every response in an evaluation assignment', () async {
      late http.Request request;
      final api = AssessmentApiClient(
        accessToken: 'test-token',
        client: MockClient((value) async {
          request = value;
          return http.Response('', 204);
        }),
      );

      await api.clearTermEvaluationAssignment(
        assignmentId: 14,
        schoolId: 'SCHOOL-1',
      );

      expect(request.method, 'DELETE');
      expect(
        request.url.path,
        endsWith('/term-evaluations/assignments/14/responses'),
      );
      expect(request.url.queryParameters['customSchoolId'], 'SCHOOL-1');
    });

    test('finalizes the class-teacher wording and comment', () async {
      late http.Request request;
      final api = AssessmentApiClient(
        accessToken: 'test-token',
        client: MockClient((value) async {
          request = value;
          return http.Response('{"status":"FINALIZED"}', 200);
        }),
      );

      await api.finalizeTermEvaluationReview(
        studentId: 'STU/1',
        schoolId: 'SCHOOL-1',
        termId: 7,
        staffId: 'CLASS-1',
        finalRatings: {'ATTENTIVENESS': 'Excellent'},
        comment: 'Consistent progress.',
      );

      expect(request.method, 'POST');
      expect(request.url.path, endsWith('/students/STU%2F1/finalize'));
      expect(request.url.queryParameters['termId'], '7');
      expect(request.url.queryParameters['staffId'], 'CLASS-1');
      expect(request.body, contains('"ATTENTIVENESS":"Excellent"'));
      expect(request.body, contains('"comment":"Consistent progress."'));
    });

    test('saves a student comment without sending it to leadership', () async {
      late http.Request request;
      final api = AssessmentApiClient(
        accessToken: 'test-token',
        client: MockClient((value) async {
          request = value;
          return http.Response('{"status":"COMMENTS_IN_PROGRESS"}', 200);
        }),
      );

      await api.saveTermEvaluationComment(
        studentId: 'STU/1',
        schoolId: 'SCHOOL-1',
        termId: 7,
        comment: 'Consistent progress.',
      );

      expect(request.method, 'PUT');
      expect(request.url.path, endsWith('/students/STU%2F1/comment'));
      expect(request.body, contains('"comment":"Consistent progress."'));
    });

    test('sends all saved class comments to leadership', () async {
      late http.Request request;
      final api = AssessmentApiClient(
        accessToken: 'test-token',
        client: MockClient((value) async {
          request = value;
          return http.Response(
            '{"status":"READY_FOR_LEADERSHIP","studentsSubmitted":2}',
            200,
          );
        }),
      );

      final result = await api.submitTermEvaluationClassComments(
        assignmentId: 14,
        schoolId: 'SCHOOL-1',
      );

      expect(request.method, 'POST');
      expect(
        request.url.path,
        endsWith('/term-evaluations/assignments/14/submit-comments'),
      );
      expect(result['studentsSubmitted'], 2);
    });

    test('bulk approves selected student evaluations', () async {
      late http.Request request;
      final api = AssessmentApiClient(
        accessToken: 'test-token',
        client: MockClient((value) async {
          request = value;
          return http.Response(
            '{"approved":2,"skipped":[],"requested":2}',
            200,
          );
        }),
      );

      final result = await api.approveTermEvaluationLeadershipReviews(
        schoolId: 'SCHOOL-1',
        termId: 7,
        studentIds: ['STU-1', 'STU-2'],
      );

      expect(request.method, 'POST');
      expect(
        request.url.path,
        endsWith('/term-evaluations/leadership-review/approve-batch'),
      );
      expect(request.body, contains('STU-1'));
      expect(result['approved'], 2);
    });

    test('returns an approved evaluation to the approval queue', () async {
      late http.Request request;
      final api = AssessmentApiClient(
        accessToken: 'test-token',
        client: MockClient((value) async {
          request = value;
          return http.Response('{"status":"SUBMITTED"}', 200);
        }),
      );

      await api.undoTermEvaluationLeadershipApproval(
        studentId: 'STU/1',
        schoolId: 'SCHOOL-1',
        termId: 7,
      );

      expect(request.method, 'POST');
      expect(
        request.url.path,
        endsWith('/students/STU%2F1/leadership-review/undo-approval'),
      );
      expect(request.url.queryParameters['termId'], '7');
    });

    test('sends an audited headmaster final-wording correction', () async {
      late http.Request request;
      final api = AssessmentApiClient(
        accessToken: 'test-token',
        client: MockClient((value) async {
          request = value;
          return http.Response('{"status":"FINALIZED"}', 200);
        }),
      );

      await api.adjustFinalTermEvaluationWordings(
        studentId: 'STU/1',
        schoolId: 'SCHOOL-1',
        termId: 7,
        finalRatings: {'ATTENTIVENESS': 'Excellent'},
        reason: 'Verified against the signed class record',
      );

      expect(request.method, 'POST');
      expect(request.url.path, endsWith('/students/STU%2F1/final-wordings'));
      expect(request.url.queryParameters['termId'], '7');
      expect(request.body, contains('"ATTENTIVENESS":"Excellent"'));
      expect(
        request.body,
        contains('Verified against the signed class record'),
      );
    });

    test(
      'requests a comment suggestion from the current final wording',
      () async {
        late http.Request request;
        final api = AssessmentApiClient(
          accessToken: 'test-token',
          client: MockClient((value) async {
            request = value;
            return http.Response(
              '{"available":true,"suggestion":"A positive comment."}',
              200,
            );
          }),
        );

        final result = await api.suggestTermEvaluationComment(
          studentId: 'STU/1',
          schoolId: 'SCHOOL-1',
          termId: 7,
          variant: 2,
          finalRatings: {'ATTENTIVENESS': 'Good'},
        );

        expect(request.method, 'POST');
        expect(
          request.url.path,
          endsWith('/students/STU%2F1/comment-suggestion'),
        );
        expect(request.url.queryParameters['variant'], '2');
        expect(request.body, contains('"finalRatings"'));
        expect(request.body, contains('"ATTENTIVENESS":"Good"'));
        expect(result['suggestion'], 'A positive comment.');
      },
    );
  });

  group('AssessmentApiClient report corrections', () {
    test('loads the eligible correction approvers', () async {
      late http.Request request;
      final api = AssessmentApiClient(
        accessToken: 'test-token',
        client: MockClient((value) async {
          request = value;
          return http.Response(
            '[{"id":2,"username":"head@example.com","name":"Kofi Nketia","staffId":"STF-2","role":"HEAD_TEACHER"}]',
            200,
          );
        }),
      );

      final result = await api.getReportCorrectionApprovers(
        customSchoolId: 'SCHOOL-1',
      );

      expect(request.method, 'GET');
      expect(
        request.url.path,
        endsWith('/report-corrections/schools/SCHOOL-1/approvers'),
      );
      expect(result.single['name'], 'Kofi Nketia');
      expect(result.single['staffId'], 'STF-2');
    });

    test('submits the proposed score without directly changing it', () async {
      late http.Request request;
      final api = AssessmentApiClient(
        accessToken: 'test-token',
        client: MockClient((value) async {
          request = value;
          return http.Response('{"id":4,"status":"PENDING"}', 200);
        }),
      );

      final result = await api.requestReportScoreCorrection(
        customSchoolId: 'SCHOOL-1',
        studentId: 'STU-1',
        assessmentId: 'ASM-1',
        proposedScore: 18,
        proposedRemarks: 'Corrected',
        reason: 'Transcription error',
        assignedApprover: 'head@example.com',
      );

      expect(request.method, 'POST');
      expect(
        request.url.path,
        endsWith('/report-corrections/schools/SCHOOL-1/score-requests'),
      );
      expect(request.body, contains('"proposedScore":18.0'));
      expect(request.body, contains('"reason":"Transcription error"'));
      expect(request.body, contains('"assignedApprover":"head@example.com"'));
      expect(result['status'], 'PENDING');
    });

    test('approves a correction without regenerating it', () async {
      late http.Request request;
      final api = AssessmentApiClient(
        accessToken: 'test-token',
        client: MockClient((value) async {
          request = value;
          return http.Response(
            '{"id":4,"status":"APPROVED_REGENERATION_REQUIRED"}',
            200,
          );
        }),
      );

      final result = await api.decideReportCorrection(
        customSchoolId: 'SCHOOL-1',
        requestId: 4,
        approve: true,
        note: 'Verified',
      );

      expect(request.method, 'POST');
      expect(
        request.url.path,
        endsWith('/report-corrections/schools/SCHOOL-1/4/approve'),
      );
      expect(request.body, contains('"note":"Verified"'));
      expect(result['status'], 'APPROVED_REGENERATION_REQUIRED');
    });

    test(
      'regenerates and publishes an approved correction in stages',
      () async {
        final requests = <http.Request>[];
        final api = AssessmentApiClient(
          accessToken: 'test-token',
          client: MockClient((request) async {
            requests.add(request);
            if (request.url.path.endsWith('/regenerate')) {
              return http.Response(
                '{"id":4,"status":"REGENERATED_AWAITING_PUBLICATION"}',
                200,
              );
            }
            return http.Response('{"id":4,"status":"REPUBLISHED"}', 200);
          }),
        );

        final regenerated = await api.regenerateReportCorrection(
          customSchoolId: 'SCHOOL-1',
          requestId: 4,
        );
        final published = await api.publishReportCorrection(
          customSchoolId: 'SCHOOL-1',
          requestId: 4,
        );

        expect(requests, hasLength(2));
        expect(requests[0].method, 'POST');
        expect(
          requests[0].url.path,
          endsWith('/report-corrections/schools/SCHOOL-1/4/regenerate'),
        );
        expect(
          requests[1].url.path,
          endsWith('/report-corrections/schools/SCHOOL-1/4/publish'),
        );
        expect(regenerated['status'], 'REGENERATED_AWAITING_PUBLICATION');
        expect(published['status'], 'REPUBLISHED');
      },
    );
  });
}
