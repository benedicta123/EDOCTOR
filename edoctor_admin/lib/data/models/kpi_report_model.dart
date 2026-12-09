class KpiSeriesPoint {
  final String label;
  final int patients;
  final int consultations;
  final int hospitalAppointments;
  final int orders;
  final double revenue;

  const KpiSeriesPoint({
    required this.label,
    required this.patients,
    required this.consultations,
    required this.hospitalAppointments,
    required this.orders,
    required this.revenue,
  });

  factory KpiSeriesPoint.fromJson(Map<String, dynamic> json) => KpiSeriesPoint(
        label: json['label'] as String? ?? '',
        patients: (json['patients'] as num?)?.toInt() ?? 0,
        consultations: (json['consultations'] as num?)?.toInt() ?? 0,
        hospitalAppointments:
            (json['hospital_appointments'] as num?)?.toInt() ?? 0,
        orders: (json['orders'] as num?)?.toInt() ?? 0,
        revenue: (json['revenue'] as num?)?.toDouble() ?? 0.0,
      );
}

class DepartmentStat {
  final String department;
  final int total;

  const DepartmentStat({required this.department, required this.total});

  factory DepartmentStat.fromJson(Map<String, dynamic> json) => DepartmentStat(
        department: json['department'] as String? ?? 'Autre',
        total: (json['total'] as num?)?.toInt() ?? 0,
      );
}

class KpiReportModel {
  final String period;
  final String startDate;
  final String endDate;

  // Patients
  final int newPatients;
  final int prevPatients;
  final double patientsGrowthPct;

  // Téléconsultations
  final int consultationsTotal;
  final int prevConsultationsTotal;
  final int consultationsCompleted;
  final double pickupRate;
  final double consultationsGrowthPct;

  // Rendez-vous hôpital
  final int apptTotal;
  final int prevApptTotal;
  final int apptHonored;
  final int apptMissed;
  final double attendanceRate;
  final double apptGrowthPct;

  // Pharmacie & Ordonnances
  final int prescriptions;
  final int orders;
  final int prevOrders;
  final double conversionRate;
  final double ordersGrowthPct;

  // Revenus
  final double grossRevenueFcfa;
  final double prevGrossRevenueFcfa;
  final double commissionFcfa;
  final double revenueGrowthPct;

  // Réclamations
  final int claimsTotal;
  final int claimsResolved;
  final double claimResolutionRate;

  final List<KpiSeriesPoint> series;
  final List<DepartmentStat> topDepartments;

  const KpiReportModel({
    required this.period,
    required this.startDate,
    required this.endDate,
    required this.newPatients,
    required this.prevPatients,
    required this.patientsGrowthPct,
    required this.consultationsTotal,
    required this.prevConsultationsTotal,
    required this.consultationsCompleted,
    required this.pickupRate,
    required this.consultationsGrowthPct,
    required this.apptTotal,
    required this.prevApptTotal,
    required this.apptHonored,
    required this.apptMissed,
    required this.attendanceRate,
    required this.apptGrowthPct,
    required this.prescriptions,
    required this.orders,
    required this.prevOrders,
    required this.conversionRate,
    required this.ordersGrowthPct,
    required this.grossRevenueFcfa,
    required this.prevGrossRevenueFcfa,
    required this.commissionFcfa,
    required this.revenueGrowthPct,
    required this.claimsTotal,
    required this.claimsResolved,
    required this.claimResolutionRate,
    required this.series,
    required this.topDepartments,
  });

  factory KpiReportModel.fromJson(Map<String, dynamic> json) {
    final range = json['range'] as Map<String, dynamic>? ?? {};
    final kpis = json['kpis'] as Map<String, dynamic>? ?? {};
    final p = kpis['new_patients'] as Map<String, dynamic>? ?? {};
    final c = kpis['consultations'] as Map<String, dynamic>? ?? {};
    final a = kpis['hospital_appointments'] as Map<String, dynamic>? ?? {};
    final ph = kpis['pharmacy'] as Map<String, dynamic>? ?? {};
    final r = kpis['revenue'] as Map<String, dynamic>? ?? {};
    final cl = kpis['claims'] as Map<String, dynamic>? ?? {};

    return KpiReportModel(
      period: json['period'] as String? ?? 'month',
      startDate: range['start'] as String? ?? '',
      endDate: range['end'] as String? ?? '',
      newPatients: (p['value'] as num?)?.toInt() ?? 0,
      prevPatients: (p['previous'] as num?)?.toInt() ?? 0,
      patientsGrowthPct: (p['growth_pct'] as num?)?.toDouble() ?? 0.0,
      consultationsTotal: (c['total'] as num?)?.toInt() ?? 0,
      prevConsultationsTotal: (c['previous'] as num?)?.toInt() ?? 0,
      consultationsCompleted: (c['completed'] as num?)?.toInt() ?? 0,
      pickupRate: (c['pickup_rate'] as num?)?.toDouble() ?? 0.0,
      consultationsGrowthPct: (c['growth_pct'] as num?)?.toDouble() ?? 0.0,
      apptTotal: (a['total'] as num?)?.toInt() ?? 0,
      prevApptTotal: (a['previous'] as num?)?.toInt() ?? 0,
      apptHonored: (a['honored'] as num?)?.toInt() ?? 0,
      apptMissed: (a['missed'] as num?)?.toInt() ?? 0,
      attendanceRate: (a['attendance_rate'] as num?)?.toDouble() ?? 0.0,
      apptGrowthPct: (a['growth_pct'] as num?)?.toDouble() ?? 0.0,
      prescriptions: (ph['prescriptions'] as num?)?.toInt() ?? 0,
      orders: (ph['orders'] as num?)?.toInt() ?? 0,
      prevOrders: (ph['previous_orders'] as num?)?.toInt() ?? 0,
      conversionRate: (ph['conversion_rate'] as num?)?.toDouble() ?? 0.0,
      ordersGrowthPct: (ph['growth_pct'] as num?)?.toDouble() ?? 0.0,
      grossRevenueFcfa: (r['gross_fcfa'] as num?)?.toDouble() ?? 0.0,
      prevGrossRevenueFcfa: (r['previous_fcfa'] as num?)?.toDouble() ?? 0.0,
      commissionFcfa: (r['commission_fcfa'] as num?)?.toDouble() ?? 0.0,
      revenueGrowthPct: (r['growth_pct'] as num?)?.toDouble() ?? 0.0,
      claimsTotal: (cl['total'] as num?)?.toInt() ?? 0,
      claimsResolved: (cl['resolved'] as num?)?.toInt() ?? 0,
      claimResolutionRate: (cl['resolution_rate'] as num?)?.toDouble() ?? 100.0,
      series: (json['series'] as List? ?? [])
          .map((e) => KpiSeriesPoint.fromJson(e as Map<String, dynamic>))
          .toList(),
      topDepartments: (json['top_departments'] as List? ?? [])
          .map((e) => DepartmentStat.fromJson(e as Map<String, dynamic>))
          .toList(),
    );
  }
}
