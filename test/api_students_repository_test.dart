import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:school_management_app/src/students/data/api_students_repository.dart';
import 'package:school_management_app/src/students/domain/student_models.dart';
import 'package:school_management_app/src/fees/domain/class_requirement_models.dart';

void main() {
  test('loads the register when a legacy birth date uses MM/DD/YYYY', () async {
    final client = MockClient((request) async {
      final path = request.url.path;
      if (path.endsWith('/api/v1/current-term/SCH-001')) {
        return _json({
          'id': 44,
          'academicYear': {'name': '2026-2027'},
          'termType': {'name': 'First Term'},
          'startDate': '2026-08-25',
          'endDate': '2026-12-11',
        });
      }
      if (path.endsWith('/api/students/schools/SCH-001/students/filter')) {
        return _json([
          {
            'customStudentId': 'STU-001',
            'firstName': 'Kojo',
            'lastName': 'Boateng',
            'status': 'ACTIVE',
            'dateOfBirth': '04/10/2013',
          },
        ]);
      }
      if (path.endsWith('/api/students/schools/SCH-001/students/STU-001')) {
        return _json({
          'customStudentId': 'STU-001',
          'firstName': 'Kojo',
          'lastName': 'Boateng',
          'status': 'ACTIVE',
          'gradeName': 'Basic 1',
          'genderName': 'Male',
          'dateOfBirth': '04/10/2013',
        });
      }
      if (path.contains('/attendance/student/')) {
        return _json({'attendanceRate': 95, 'recentAttendanceRecords': []});
      }
      return http.Response('{}', 404);
    });
    final repository = ApiStudentsRepository(
      customSchoolId: 'SCH-001',
      accessToken: 'token',
      client: client,
    );

    final students = await repository.getEnrolledStudents();

    expect(students, hasLength(1));
    expect(students.single.dateOfBirth, DateTime(2013, 4, 10));
  });

  test(
    'loads reversals only for payment roles and keeps adjustments separate',
    () async {
      var reversalRequests = 0;
      final client = MockClient((request) async {
        final path = request.url.path;
        if (path.endsWith('/api/v1/current-term/SCH-001')) {
          return _json({
            'id': 44,
            'academicYear': {'name': '2026-2027'},
            'termType': {'name': 'Second Term'},
            'startDate': '2026-07-01',
            'endDate': '2026-07-19',
          });
        }
        if (path.endsWith('/api/students/schools/SCH-001/students/STU-001')) {
          return _json({
            'customStudentId': 'STU-001',
            'firstName': 'Kofi',
            'lastName': 'Moley',
            'status': 'ACTIVE',
            'gradeName': 'KG1',
            'genderName': 'Male',
            'dateOfBirth': '2020-01-02',
            'address': {
              'houseNumber': '24',
              'streetName': null,
              'cityName': 'Accra',
            },
          });
        }
        if (path.endsWith('/fee-account')) {
          return _json({
            'termId': 44,
            'customStudentId': 'STU-001',
            'totalFees': 1000,
            'totalAdjustments': 0,
            'totalExpected': 1000,
            'totalPaid': 0,
            'balance': 1000,
            'assessments': [
              {'assessmentId': 501, 'feeName': 'Tuition Fee', 'amount': 1000},
            ],
            'adjustments': [],
            'payments': [
              {
                'paymentId': 81,
                'amount': 250,
                'refundedAmount': 250,
                'netAmount': 0,
                'paymentDate': [2026, 7, 11, 10, 30],
                'paymentMethod': 'Cash',
                'referenceNumber': 'RCPT-0081',
                'receivedBy': 'Kofi Nketia',
                'status': 'REVERSED',
                'statusReason': 'Reversed under REV-0081',
              },
            ],
          });
        }
        if (path.endsWith('/api/payments/schools/SCH-001/reversals')) {
          reversalRequests++;
          return _json([
            {
              'id': 91,
              'paymentId': 81,
              'paymentReference': 'RCPT-0081',
              'customStudentId': 'STU-001',
              'studentName': 'Kofi Moley',
              'termId': 44,
              'amount': 250,
              'status': 'APPROVED',
              'reason': 'Payment entered for the wrong student',
              'requesterName': 'Kofi Nketia',
              'approverName': 'Efua Nyarko',
              'decidedByName': 'Efua Nyarko',
              'reversalReference': 'REV-0081',
              'createdAt': [2026, 7, 12, 9, 0],
              'decidedAt': [2026, 7, 12, 9, 30],
            },
          ]);
        }
        if (path.endsWith('/api/schools/SCH-001/fee-adjustments')) {
          return _json([
            {
              'id': 71,
              'customStudentId': 'STU-001',
              'studentName': 'Kofi Moley',
              'studentId': 1,
              'termId': 44,
              'termName': 'Second Term',
              'feeId': 501,
              'feeName': 'Tuition Fee',
              'adjustmentTypeId': 1,
              'adjustmentType': 'Discount',
              'amount': -25,
              'description': 'Pending support',
              'status': 'PENDING_APPROVAL',
              'createdByType': 'ADMINISTRATOR',
              'createdById': 9,
              'createdDate': '2026-07-10T09:00:00',
              'assignedApproverId': 12,
              'assignedApproverName': 'Efua Nyarko',
            },
          ]);
        }
        if (path.contains('/attendance/student/')) {
          return _json({'attendanceRate': 0, 'recentAttendanceRecords': []});
        }
        fail('Unexpected request: ${request.method} ${request.url}');
      });
      Future<EnrolledStudent> load(String role) => ApiStudentsRepository(
        customSchoolId: 'SCH-001',
        viewerRole: role,
        accessToken: 'token',
        client: client,
      ).getStudent('STU-001');

      final restricted = await load('SECRETARY');
      expect(restricted.address, '24, Accra');
      expect(restricted.paymentReversals, isEmpty);
      expect(reversalRequests, 0);
      final student = await load('BURSAR');
      expect(reversalRequests, 1);
      expect(student.feeAdjustments, hasLength(1));
      expect(student.feeAdjustments.single.id, '71');
      expect(
        student.feeAdjustments.single.status,
        StudentFeeAdjustmentStatus.pending,
      );
      expect(student.payments, hasLength(1));
      expect(student.payments.single.recordedAmount, 250);
      expect(student.payments.single.amount, 0);
      expect(student.payments.single.refundedAmount, 250);
      expect(student.payments.single.isReversed, isTrue);
      expect(student.paymentReversals, hasLength(1));
      expect(student.paymentReversals.single.reversalReference, 'REV-0081');
      expect(
        student.paymentReversals.single.reason,
        'Payment entered for the wrong student',
      );
    },
  );

  for (final hasPublished in [false, true]) {
    test(
      'shows approved unpublished items alongside only the active published obligations (revision: $hasPublished)',
      () async {
        final publishedItem = {
          'itemId': 801,
          'itemKey': 'books',
          'name': 'Exercise books',
          'quantity': 5,
          'unit': 'pieces',
          'dueDate': '2026-09-10',
        };
        final client = MockClient((request) async {
          final path = request.url.path;
          if (path.endsWith('/api/v1/current-term/SCH-001')) {
            return _json({
              'id': 44,
              'academicYear': {'name': '2026-2027'},
              'termType': {'name': 'First Term'},
              'startDate': '2026-08-25',
              'endDate': '2026-12-11',
            });
          }
          if (path.endsWith('/api/students/schools/SCH-001/students/STU-001')) {
            return _json({
              'customStudentId': 'STU-001',
              'firstName': 'Kojo',
              'lastName': 'Boateng',
              'status': 'ACTIVE',
              'gradeLevel': {'id': 7, 'name': 'Creche'},
              'genderName': 'Male',
              'dateOfBirth': '2020-01-02',
            });
          }
          if (path.endsWith('/api/schools/SCH-001/class-requirements')) {
            return _json([
              if (hasPublished)
                {
                  'requirementId': 89,
                  'className': 'Creche',
                  'gradeLevelId': 7,
                  'status': 'PUBLISHED',
                  'items': [publishedItem],
                },
              {
                'requirementId': 90,
                'className': 'Creche',
                'gradeLevelId': 7,
                'status': 'APPROVED',
                'hasPublishedVersion': hasPublished,
                'publishedItems': hasPublished ? [publishedItem] : [],
                'items': [
                  {...publishedItem, 'itemId': 901, 'quantity': 10},
                  if (hasPublished)
                    {
                      'itemId': 902,
                      'itemKey': 'pencils',
                      'name': 'Pencils',
                      'quantity': 4,
                      'unit': 'pieces',
                    },
                ],
              },
            ]);
          }
          if (path.endsWith('/students/STU-001/requirements')) {
            return _json({
              'studentId': 'STU-001',
              'classRequirementId': hasPublished ? 89 : null,
              'items': hasPublished
                  ? [
                      {
                        'obligationId': 41,
                        'itemId': 801,
                        'itemKey': 'books',
                        'requiredQuantity': 5,
                        'receivedQuantity': 2,
                        'status': 'PARTIAL',
                      },
                    ]
                  : [],
              'customRequirements': [],
            });
          }
          if (path.contains('/attendance/student/')) {
            return _json({'attendanceRate': 0, 'recentAttendanceRecords': []});
          }
          return http.Response('{}', 404);
        });
        final repository = ApiStudentsRepository(
          customSchoolId: 'SCH-001',
          accessToken: 'token',
          client: client,
        );

        final student = await repository.getStudent('STU-001');
        expect(student.requirements, hasLength(hasPublished ? 2 : 1));
        final preview = student.requirements.singleWhere(
          (item) => item.status == StudentRequirementStatus.awaitingPublication,
        );
        expect(preview.name, hasPublished ? 'Pencils' : 'Exercise books');
        expect(preview.id, isEmpty);
        expect(preview.requiredQuantity, hasPublished ? 4 : 10);
        expect(student.requirementsAwaitingPublication, 1);
        expect(student.requirementsOutstanding, hasPublished ? 1 : 0);
        if (hasPublished) {
          final active = student.requirements.singleWhere(
            (item) => item.id == '41',
          );
          expect(active.requiredQuantity, 5);
          expect(active.receivedQuantity, 2);
          expect(active.status, StudentRequirementStatus.partial);
        }
      },
    );
  }

  for (final studentSpecific in [false, true]) {
    test(
      'quantity adjustment uses the student obligation and preserves the required quantity until approval (student-specific: $studentSpecific)',
      () async {
        var approved = false;
        var anotherPending = false;
        Map<String, dynamic>? submitted;
        final client = MockClient((request) async {
          final path = request.url.path;
          if (path.endsWith('/api/v1/current-term/SCH-001')) {
            return _json({
              'id': 44,
              'academicYear': {'name': '2026-2027'},
              'termType': {'name': 'First Term'},
              'startDate': '2026-08-25',
              'endDate': '2026-12-11',
            });
          }
          if (path.endsWith('/api/students/schools/SCH-001/students/STU-001')) {
            return _json({
              'customStudentId': 'STU-001',
              'firstName': 'Kojo',
              'lastName': 'Boateng',
              'status': 'ACTIVE',
              'gradeLevel': {'id': 7, 'name': 'Creche'},
              'dateOfBirth': '2020-01-02',
            });
          }
          if (path.endsWith('/class-requirements')) {
            return _json(
              studentSpecific
                  ? []
                  : [
                      {
                        'requirementId': 90,
                        'className': 'Creche',
                        'gradeLevelId': 7,
                        'status': 'PUBLISHED',
                        'items': [
                          {
                            'itemId': 901,
                            'name': 'Exercise books',
                            'quantity': 5,
                            'unit': 'books',
                          },
                        ],
                      },
                    ],
            );
          }
          if (path.endsWith('/items/41/quantity-adjustment')) {
            expect(request.method, 'POST');
            submitted = Map<String, dynamic>.from(
              jsonDecode(request.body) as Map,
            );
            return _json({});
          }
          if (path.endsWith('/students/STU-001/requirements')) {
            final adjustment = {
              'adjustmentId': 33,
              'type': anotherPending
                  ? 'INCREASED_QUANTITY'
                  : 'REDUCED_QUANTITY',
              'adjustedQuantity': anotherPending ? 4 : 3,
              'reason': 'Individual requirement',
              'workflowStatus': approved && !anotherPending
                  ? 'ACTIVE'
                  : 'PENDING_APPROVAL',
            };
            return _json({
              'studentId': 'STU-001',
              'classRequirementId': studentSpecific ? null : 90,
              'items': studentSpecific
                  ? []
                  : [
                      {
                        'itemId': 901,
                        'obligationId': 41,
                        'baseQuantity': 5,
                        'requiredQuantity': approved ? 3 : 5,
                        'receivedQuantity': 2,
                        'status': 'PARTIAL',
                        'quantityAdjusted': approved,
                        'adjustment': adjustment,
                      },
                    ],
              'customRequirements': studentSpecific
                  ? [
                      {
                        'obligationId': 41,
                        'name': 'Exercise books',
                        'unit': 'books',
                        'quantity': approved ? 3 : 5,
                        'receivedQuantity': 2,
                        'workflowStatus': 'ACTIVE',
                        'requirementStatus': 'PARTIAL',
                        'quantityAdjusted': approved,
                        'adjustment': adjustment,
                      },
                    ]
                  : [],
            });
          }
          if (path.contains('/attendance/student/')) {
            return _json({'attendanceRate': 0, 'recentAttendanceRecords': []});
          }
          return http.Response('{}', 404);
        });
        final repository = ApiStudentsRepository(
          customSchoolId: 'SCH-001',
          accessToken: 'token',
          client: client,
        );
        await repository.adjustStudentItemQuantity(
          studentId: 'STU-001',
          requirementId: '41',
          adjustedQuantity: 3,
          reason: 'Individual requirement',
          approverId: 12,
          submit: true,
        );
        expect(submitted, {
          'adjustedQuantity': 3,
          'reason': 'Individual requirement',
          'submit': true,
          'approverId': 12,
        });

        final pending = (await repository.getStudent(
          'STU-001',
        )).requirements.single;
        expect(pending.requiredQuantity, 5);
        expect(pending.receivedQuantity, 2);
        expect(pending.quantityAdjustment?.adjustedQuantity, 3);
        expect(pending.hasPendingItemChange, isTrue);
        expect(pending.hasAppliedAdjustment, isFalse);

        approved = true;
        final item = (await repository.getStudent(
          'STU-001',
        )).requirements.single;
        expect(item.requiredQuantity, 3);
        expect(item.receivedQuantity, 2);
        expect(
          item.quantityAdjustment?.workflowStatus,
          StudentSpecificRequirementStatus.active,
        );
        expect(item.hasPendingItemChange, isFalse);
        expect(item.hasAppliedAdjustment, isTrue);

        anotherPending = true;
        final changedAgain = (await repository.getStudent(
          'STU-001',
        )).requirements.single;
        expect(changedAgain.requiredQuantity, 3);
        expect(changedAgain.hasAppliedAdjustment, isTrue);
        expect(changedAgain.hasPendingItemChange, isTrue);
        expect(changedAgain.quantityAdjustment?.adjustedQuantity, 4);
      },
    );
  }

  test('loads all adjustments for the selected student item', () async {
    final client = MockClient((request) async {
      expect(request.method, 'GET');
      expect(
        request.url.path,
        endsWith(
          '/api/schools/SCH-001/students/STU-001/requirement-collections/items/41/adjustments',
        ),
      );
      return _json([
        {
          'adjustmentId': 22,
          'type': 'REDUCED_QUANTITY',
          'previousQuantity': 4,
          'adjustedQuantity': 3,
          'workflowStatus': 'ACTIVE',
          'reason': 'Revised quantity',
          'requesterName': 'Ben Benasco',
          'reviewerName': 'Julis Attaka',
          'createdAt': [2026, 12, 17, 15, 30],
          'reviewedAt': '2026-12-18T09:15:00',
        },
        {
          'adjustmentId': 21,
          'type': 'INCREASED_QUANTITY',
          'previousQuantity': 2,
          'adjustedQuantity': 4,
          'workflowStatus': 'ACTIVE',
          'reason': 'Additional items',
        },
      ]);
    });
    final repository = ApiStudentsRepository(
      customSchoolId: 'SCH-001',
      accessToken: 'token',
      client: client,
    );

    final history = await repository.getItemAdjustmentHistory(
      studentId: 'STU-001',
      requirementId: '41',
    );

    expect(history.map((item) => item.adjustmentId), [22, 21]);
    expect(history.first.previousQuantity, 4);
    expect(history.first.adjustedQuantity, 3);
    expect(history.first.reason, 'Revised quantity');
    expect(history.first.requesterName, 'Ben Benasco');
    expect(history.first.reviewerName, 'Julis Attaka');
    expect(history.first.createdAt, DateTime(2026, 12, 17));
    expect(history.first.reviewedAt, DateTime(2026, 12, 18, 9, 15));
    expect(history.last.reason, 'Additional items');
  });

  test(
    'loads item receipt history and combines selected receipt PDFs',
    () async {
      final requests = <Uri>[];
      final client = MockClient((request) async {
        requests.add(request.url);
        if (request.url.path.endsWith('/requirement-collections')) {
          return _json([
            {
              'receiptId': 12,
              'receiptNumber': 'ITEM-0012',
              'studentId': 'STU-001',
              'studentName': 'Kojo Boateng',
              'className': 'Creche',
              'academicTerm': 'First Term 2026-2027',
              'collectedAt': '2026-08-29T10:30:00',
              'collectedBy': 'Kofi Nketia',
              'items': [
                {
                  'requirementId': 91,
                  'itemName': 'Exercise books',
                  'unit': 'books',
                  'quantityReceived': 2,
                  'totalReceived': 4,
                  'requiredQuantity': 10,
                },
              ],
            },
          ]);
        }
        if (request.url.path.endsWith(
          '/requirement-collections/receipts.pdf',
        )) {
          return http.Response.bytes(const [37, 80, 68, 70], 200);
        }
        fail('Unexpected request: ${request.method} ${request.url}');
      });
      final repository = ApiStudentsRepository(
        customSchoolId: 'SCH-001',
        accessToken: 'token',
        client: client,
      );

      final history = await repository.getStudentItemReceipts(
        studentId: 'STU-001',
      );
      final pdf = await repository.downloadStudentItemReceipts(
        studentId: 'STU-001',
        receiptIds: const [12, 9],
      );

      expect(history.single.number, 'ITEM-0012');
      expect(history.single.totalQuantityCollected, 2);
      expect(pdf, const [37, 80, 68, 70]);
      expect(requests.last.queryParameters['receiptIds'], '12,9');
    },
  );
}

http.Response _json(Object body) => http.Response(
  jsonEncode(body),
  200,
  headers: const {'content-type': 'application/json'},
);
