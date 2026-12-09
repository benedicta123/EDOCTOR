import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:excel/excel.dart' as xl;
import 'package:flutter/material.dart';

import '../../core/constants/app_colors.dart';
import '../../core/services/api_service.dart';
import '../../core/utils/file_download_helper.dart';
import '../../core/widgets/admin_shell.dart';
import '../../data/models/kpi_report_model.dart';

class KpiReportScreen extends StatefulWidget {
  const KpiReportScreen({super.key});

  @override
  State<KpiReportScreen> createState() => _KpiReportScreenState();
}

class _KpiReportScreenState extends State<KpiReportScreen> {
  String _period = 'month';
  KpiReportModel? _report;
  bool _loading = true;
  bool _exporting = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      final data = await ApiService.getKpiReport(period: _period);
      if (mounted) {
        setState(() {
          _report = data;
          _loading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = e.toString().replaceFirst('Exception: ', '');
          _loading = false;
        });
      }
    }
  }

  String _periodLabel(String p) {
    switch (p) {
      case 'week':
        return '7 derniers jours';
      case 'year':
        return '12 derniers mois';
      default:
        return '30 derniers jours';
    }
  }

  String _fmtFcfa(num v) {
    final s = v.round().toString();
    final buf = StringBuffer();
    for (int i = 0; i < s.length; i++) {
      if (i > 0 && (s.length - i) % 3 == 0) buf.write(' ');
      buf.write(s[i]);
    }
    return '${buf.toString()} FCFA';
  }

  Future<void> _exportExcel() async {
    final r = _report;
    if (r == null || _exporting) return;
    setState(() => _exporting = true);

    try {
      final excel = xl.Excel.createExcel();

      // Feuille 1 : Synthèse KPI
      final sheetKpi = excel['Synthese_KPI'];
      excel.setDefaultSheet('Synthese_KPI');
      if (excel.sheets.containsKey('Sheet1')) {
        excel.delete('Sheet1');
      }

      sheetKpi.appendRow([
        xl.TextCellValue('Indicateur Clé de Performance (KPI)'),
        xl.TextCellValue('Période actuelle'),
        xl.TextCellValue('Période précédente'),
        xl.TextCellValue('Évolution (%)'),
        xl.TextCellValue('Détail'),
      ]);

      sheetKpi.appendRow([
        xl.TextCellValue('Nouveaux patients inscrits'),
        xl.IntCellValue(r.newPatients),
        xl.IntCellValue(r.prevPatients),
        xl.DoubleCellValue(r.patientsGrowthPct),
        xl.TextCellValue('${r.startDate} au ${r.endDate}'),
      ]);
      sheetKpi.appendRow([
        xl.TextCellValue('Téléconsultations demandées'),
        xl.IntCellValue(r.consultationsTotal),
        xl.IntCellValue(r.prevConsultationsTotal),
        xl.DoubleCellValue(r.consultationsGrowthPct),
        xl.TextCellValue(
            '${r.consultationsCompleted} terminées • Prise en charge : ${r.pickupRate}%'),
      ]);
      sheetKpi.appendRow([
        xl.TextCellValue('Rendez-vous hôpital'),
        xl.IntCellValue(r.apptTotal),
        xl.IntCellValue(r.prevApptTotal),
        xl.DoubleCellValue(r.apptGrowthPct),
        xl.TextCellValue(
            '${r.apptHonored} honorés / ${r.apptMissed} ratés • Présence : ${r.attendanceRate}%'),
      ]);
      sheetKpi.appendRow([
        xl.TextCellValue('Commandes en pharmacie'),
        xl.IntCellValue(r.orders),
        xl.IntCellValue(r.prevOrders),
        xl.DoubleCellValue(r.ordersGrowthPct),
        xl.TextCellValue(
            '${r.prescriptions} ordonnances • Conversion : ${r.conversionRate}%'),
      ]);
      sheetKpi.appendRow([
        xl.TextCellValue('Volume encaissé (FCFA)'),
        xl.DoubleCellValue(r.grossRevenueFcfa),
        xl.DoubleCellValue(r.prevGrossRevenueFcfa),
        xl.DoubleCellValue(r.revenueGrowthPct),
        xl.TextCellValue('Commission eDoctor : ${_fmtFcfa(r.commissionFcfa)}'),
      ]);
      sheetKpi.appendRow([
        xl.TextCellValue('Réclamations & Litiges'),
        xl.IntCellValue(r.claimsTotal),
        xl.IntCellValue(r.claimsResolved),
        xl.DoubleCellValue(r.claimResolutionRate),
        xl.TextCellValue('Taux de résolution : ${r.claimResolutionRate}%'),
      ]);

      // Feuille 2 : Évolution chronologique
      final sheetSeries = excel['Evolution_Chronologique'];
      sheetSeries.appendRow([
        xl.TextCellValue('Période'),
        xl.TextCellValue('Nouveaux patients'),
        xl.TextCellValue('Téléconsultations'),
        xl.TextCellValue('RDV Hôpital'),
        xl.TextCellValue('Commandes Pharmacie'),
        xl.TextCellValue('Revenus (FCFA)'),
      ]);
      for (final pt in r.series) {
        sheetSeries.appendRow([
          xl.TextCellValue(pt.label),
          xl.IntCellValue(pt.patients),
          xl.IntCellValue(pt.consultations),
          xl.IntCellValue(pt.hospitalAppointments),
          xl.IntCellValue(pt.orders),
          xl.DoubleCellValue(pt.revenue),
        ]);
      }

      // Feuille 3 : Top services
      final sheetDept = excel['Services_Demandes'];
      sheetDept.appendRow([
        xl.TextCellValue('Service médical'),
        xl.TextCellValue('Nombre de réservations'),
      ]);
      for (final d in r.topDepartments) {
        sheetDept.appendRow([
          xl.TextCellValue(d.department),
          xl.IntCellValue(d.total),
        ]);
      }

      final bytes = excel.encode();
      if (bytes != null) {
        await downloadOrSaveBytes(
          Uint8List.fromList(bytes),
          'eDoctor_KPI_${r.period}_${r.endDate}.xlsx',
          mimeType:
              'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
        );
      }
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Export Excel (.xlsx) téléchargé avec succès.'),
            backgroundColor: AppColors.verified,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Erreur export Excel : $e'),
            backgroundColor: AppColors.rejected,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  Future<void> _exportPrintablePdf() async {
    final r = _report;
    if (r == null || _exporting) return;
    setState(() => _exporting = true);

    try {
      String growthHtml(double pct) {
        final sign = pct > 0 ? '+' : '';
        final color = pct >= 0 ? '#16A34A' : '#DC2626';
        return '<span style="color:$color;font-weight:700;">$sign${pct.toStringAsFixed(1)}%</span>';
      }

      final seriesRows = r.series
          .map((pt) => '''
            <tr>
              <td>${pt.label}</td>
              <td>${pt.patients}</td>
              <td>${pt.consultations}</td>
              <td>${pt.hospitalAppointments}</td>
              <td>${pt.orders}</td>
              <td>${_fmtFcfa(pt.revenue)}</td>
            </tr>
          ''')
          .join('\n');

      final deptRows = r.topDepartments.isEmpty
          ? '<tr><td colspan="2">Aucune donnée sur la période</td></tr>'
          : r.topDepartments
              .map((d) => '<tr><td>${d.department}</td><td>${d.total}</td></tr>')
              .join('\n');

      final html = '''
<!DOCTYPE html>
<html lang="fr">
<head>
  <meta charset="UTF-8" />
  <title>Rapport KPI eDoctor — ${_periodLabel(r.period)}</title>
  <style>
    body { font-family: Arial, sans-serif; color: #132A45; margin: 32px; }
    .header { display: flex; justify-content: space-between; align-items: center; border-bottom: 3px solid #529927; padding-bottom: 14px; margin-bottom: 24px; }
    .brand { font-size: 24px; font-weight: 800; color: #132A45; }
    .brand span { color: #529927; }
    .meta { text-align: right; font-size: 12px; color: #475569; }
    h2 { font-size: 16px; margin-top: 26px; margin-bottom: 10px; color: #132A45; border-left: 4px solid #529927; padding-left: 10px; }
    table { width: 100%; border-collapse: collapse; margin-top: 8px; font-size: 12.5px; }
    th, td { border: 1px solid #CBD5E1; padding: 8px 10px; text-align: left; }
    th { background: #132A45; color: #FFFFFF; }
    tr:nth-child(even) { background: #F8FAFC; }
    .print-bar { margin-bottom: 20px; }
    .btn { background: #529927; color: #fff; border: none; padding: 10px 18px; border-radius: 8px; font-weight: 700; cursor: pointer; }
    @media print { .print-bar { display: none; } }
  </style>
</head>
<body>
  <div class="print-bar">
    <button class="btn" onclick="window.print()">Imprimer / Enregistrer en PDF</button>
  </div>
  <div class="header">
    <div>
      <div class="brand"><span>e</span>Doctor — Rapport de Pilotage & KPI</div>
      <div style="font-size:13px;color:#475569;">Console Nationale de Régulation</div>
    </div>
    <div class="meta">
      <div><strong>Période :</strong> ${_periodLabel(r.period)}</div>
      <div><strong>Du</strong> ${r.startDate} <strong>au</strong> ${r.endDate}</div>
    </div>
  </div>

  <h2>1. Synthèse des Indicateurs Clés de Performance (KPI)</h2>
  <table>
    <thead>
      <tr>
        <th>Indicateur</th>
        <th>Actuel</th>
        <th>Précédent</th>
        <th>Évolution</th>
        <th>Détail opérationnel</th>
      </tr>
    </thead>
    <tbody>
      <tr>
        <td>Nouveaux patients</td>
        <td><strong>${r.newPatients}</strong></td>
        <td>${r.prevPatients}</td>
        <td>${growthHtml(r.patientsGrowthPct)}</td>
        <td>Inscriptions sur la période</td>
      </tr>
      <tr>
        <td>Téléconsultations</td>
        <td><strong>${r.consultationsTotal}</strong></td>
        <td>${r.prevConsultationsTotal}</td>
        <td>${growthHtml(r.consultationsGrowthPct)}</td>
        <td>${r.consultationsCompleted} terminées • Taux prise en charge : <strong>${r.pickupRate}%</strong></td>
      </tr>
      <tr>
        <td>Rendez-vous hôpital</td>
        <td><strong>${r.apptTotal}</strong></td>
        <td>${r.prevApptTotal}</td>
        <td>${growthHtml(r.apptGrowthPct)}</td>
        <td>${r.apptHonored} honorés / ${r.apptMissed} ratés • Présence : <strong>${r.attendanceRate}%</strong></td>
      </tr>
      <tr>
        <td>Pharmacie & Ordonnances</td>
        <td><strong>${r.orders} cmd</strong></td>
        <td>${r.prevOrders} cmd</td>
        <td>${growthHtml(r.ordersGrowthPct)}</td>
        <td>${r.prescriptions} ordonnances • Conversion : <strong>${r.conversionRate}%</strong></td>
      </tr>
      <tr>
        <td>Volume financier & Commissions</td>
        <td><strong>${_fmtFcfa(r.grossRevenueFcfa)}</strong></td>
        <td>${_fmtFcfa(r.prevGrossRevenueFcfa)}</td>
        <td>${growthHtml(r.revenueGrowthPct)}</td>
        <td>Commission eDoctor (10%) : <strong>${_fmtFcfa(r.commissionFcfa)}</strong></td>
      </tr>
      <tr>
        <td>Réclamations & Litiges</td>
        <td><strong>${r.claimsTotal}</strong></td>
        <td>—</td>
        <td>${r.claimResolutionRate}% résolus</td>
        <td>${r.claimsResolved} dossier(s) clôturé(s)</td>
      </tr>
    </tbody>
  </table>

  <h2>2. Services hospitaliers les plus demandés</h2>
  <table>
    <thead><tr><th>Service médical</th><th>Réservations</th></tr></thead>
    <tbody>$deptRows</tbody>
  </table>

  <h2>3. Détail chronologique</h2>
  <table>
    <thead>
      <tr>
        <th>Date / Mois</th>
        <th>Patients</th>
        <th>Téléconsultations</th>
        <th>RDV Hôpital</th>
        <th>Commandes</th>
        <th>Revenus</th>
      </tr>
    </thead>
    <tbody>$seriesRows</tbody>
  </table>
</body>
</html>
''';

      await openBytesInNewTab(
        Uint8List.fromList(utf8.encode(html)),
        mimeType: 'text/html; charset=utf-8',
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Erreur génération PDF : $e'),
            backgroundColor: AppColors.rejected,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AdminShell(
      currentSection: AdminSection.kpi,
      title: 'Pilotage & KPI de Croissance',
      subtitle:
          'Suivi comparatif des performances, courbes d\'évolution et exports décisionnels',
      onRefresh: _load,
      actions: [
        OutlinedButton.icon(
          onPressed: (_report == null || _exporting) ? null : _exportExcel,
          icon: const Icon(Icons.table_view_rounded, size: 18),
          label: const Text('Exporter Excel'),
          style: OutlinedButton.styleFrom(
            foregroundColor: AppColors.primary,
            side: const BorderSide(color: AppColors.primary),
          ),
        ),
        const SizedBox(width: 8),
        ElevatedButton.icon(
          onPressed:
              (_report == null || _exporting) ? null : _exportPrintablePdf,
          icon: const Icon(Icons.picture_as_pdf_rounded, size: 18),
          label: const Text('Rapport PDF'),
          style: ElevatedButton.styleFrom(
            backgroundColor: AppColors.secondary,
            foregroundColor: Colors.white,
          ),
        ),
      ],
      child: _loading
          ? const Center(
              child: CircularProgressIndicator(color: AppColors.primary),
            )
          : _error != null
              ? Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.error_outline_rounded,
                          color: AppColors.rejected, size: 40),
                      const SizedBox(height: 12),
                      Text(_error!,
                          style: const TextStyle(color: AppColors.textSecondary)),
                      const SizedBox(height: 14),
                      ElevatedButton(
                        onPressed: _load,
                        child: const Text('Réessayer'),
                      ),
                    ],
                  ),
                )
              : _buildBody(_report!),
    );
  }

  Widget _buildBody(KpiReportModel r) {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Barre de sélection de période
          Wrap(
            spacing: 12,
            runSpacing: 12,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.date_range_rounded,
                      color: AppColors.secondary, size: 20),
                  const SizedBox(width: 8),
                  Text(
                    'Période analysée : ${r.startDate} → ${r.endDate}',
                    style: const TextStyle(
                      fontWeight: FontWeight.w700,
                      color: AppColors.textPrimary,
                    ),
                  ),
                ],
              ),
              SegmentedButton<String>(
                segments: const [
                  ButtonSegment(value: 'week', label: Text('7 jours')),
                  ButtonSegment(value: 'month', label: Text('30 jours')),
                  ButtonSegment(value: 'year', label: Text('12 mois')),
                ],
                selected: {_period},
                onSelectionChanged: (s) {
                  final next = s.first;
                  if (next != _period) {
                    setState(() => _period = next);
                    _load();
                  }
                },
              ),
            ],
          ),
          const SizedBox(height: 22),

          // Grille des 6 KPIs
          LayoutBuilder(
            builder: (context, constraints) {
              final cols = constraints.maxWidth >= 1100
                  ? 3
                  : (constraints.maxWidth >= 700 ? 2 : 1);
              final cardWidth =
                  (constraints.maxWidth - ((cols - 1) * 16)) / cols;
              return Wrap(
                spacing: 16,
                runSpacing: 16,
                children: [
                  _kpiTile(
                    width: cardWidth,
                    title: 'Nouveaux Patients',
                    value: '${r.newPatients}',
                    growthPct: r.patientsGrowthPct,
                    subtitle: 'Précédent : ${r.prevPatients}',
                    icon: Icons.person_add_alt_1_rounded,
                    color: AppColors.primary,
                  ),
                  _kpiTile(
                    width: cardWidth,
                    title: 'Téléconsultations',
                    value: '${r.consultationsTotal}',
                    growthPct: r.consultationsGrowthPct,
                    subtitle:
                        '${r.consultationsCompleted} terminées • Prise en charge : ${r.pickupRate}%',
                    icon: Icons.video_call_rounded,
                    color: const Color(0xFF0284C7),
                  ),
                  _kpiTile(
                    width: cardWidth,
                    title: 'RDV Hôpital (Présentiel)',
                    value: '${r.apptTotal}',
                    growthPct: r.apptGrowthPct,
                    subtitle:
                        '${r.apptHonored} honorés / ${r.apptMissed} ratés • Présence : ${r.attendanceRate}%',
                    icon: Icons.event_available_rounded,
                    color: const Color(0xFF7C3AED),
                  ),
                  _kpiTile(
                    width: cardWidth,
                    title: 'Conversion Pharmacie',
                    value: '${r.orders} cmd',
                    growthPct: r.ordersGrowthPct,
                    subtitle:
                        '${r.prescriptions} ordonnances • Conversion : ${r.conversionRate}%',
                    icon: Icons.local_pharmacy_rounded,
                    color: const Color(0xFFD97706),
                  ),
                  _kpiTile(
                    width: cardWidth,
                    title: 'Volume Encaissé',
                    value: _fmtFcfa(r.grossRevenueFcfa),
                    growthPct: r.revenueGrowthPct,
                    subtitle:
                        'Commission eDoctor (10%) : ${_fmtFcfa(r.commissionFcfa)}',
                    icon: Icons.payments_rounded,
                    color: AppColors.verified,
                  ),
                  _kpiTile(
                    width: cardWidth,
                    title: 'Résolution Litiges',
                    value: '${r.claimResolutionRate}%',
                    growthPct: null,
                    subtitle:
                        '${r.claimsResolved} résolues sur ${r.claimsTotal} réclamation(s)',
                    icon: Icons.verified_user_rounded,
                    color: AppColors.secondary,
                  ),
                ],
              );
            },
          ),
          const SizedBox(height: 24),

          // Graphiques d'évolution
          LayoutBuilder(
            builder: (context, constraints) {
              final twoCols = constraints.maxWidth >= 980;
              if (twoCols) {
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: _buildActivityChartCard(r)),
                    const SizedBox(width: 16),
                    Expanded(child: _buildRevenueChartCard(r)),
                  ],
                );
              }
              return Column(
                children: [
                  _buildActivityChartCard(r),
                  const SizedBox(height: 16),
                  _buildRevenueChartCard(r),
                ],
              );
            },
          ),
          const SizedBox(height: 24),

          // Services les plus demandés
          _buildDepartmentsCard(r),
        ],
      ),
    );
  }

  Widget _kpiTile({
    required double width,
    required String title,
    required String value,
    required double? growthPct,
    required String subtitle,
    required IconData icon,
    required Color color,
  }) {
    final isPositive = (growthPct ?? 0) >= 0;
    final badgeBg =
        isPositive ? AppColors.verifiedBg : AppColors.rejectedBg;
    final badgeColor =
        isPositive ? AppColors.verified : AppColors.rejected;

    return Container(
      width: width,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(icon, color: color, size: 22),
              ),
              const Spacer(),
              if (growthPct != null)
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: badgeBg,
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        isPositive
                            ? Icons.trending_up_rounded
                            : Icons.trending_down_rounded,
                        size: 14,
                        color: badgeColor,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        '${growthPct > 0 ? '+' : ''}${growthPct.toStringAsFixed(1)}%',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: badgeColor,
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
          const SizedBox(height: 14),
          Text(
            title,
            style: const TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: AppColors.textSecondary,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            value,
            style: const TextStyle(
              fontSize: 24,
              fontWeight: FontWeight.w800,
              color: AppColors.textPrimary,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            subtitle,
            style: const TextStyle(
              fontSize: 12,
              color: AppColors.textMuted,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildActivityChartCard(KpiReportModel r) {
    final maxVal = r.series.fold<int>(1, (m, p) {
      final localMax = math.max(
          p.patients, math.max(p.consultations, p.hospitalAppointments));
      return math.max(m, localMax);
    });

    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Évolution de l\'activité',
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w800,
              color: AppColors.textPrimary,
            ),
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 14,
            children: [
              _legendDot(AppColors.primary, 'Patients'),
              _legendDot(const Color(0xFF0284C7), 'Téléconsultations'),
              _legendDot(const Color(0xFF7C3AED), 'RDV Hôpital'),
            ],
          ),
          const SizedBox(height: 18),
          SizedBox(
            height: 210,
            child: r.series.isEmpty
                ? const Center(child: Text('Aucune donnée'))
                : Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: r.series.asMap().entries.map((entry) {
                      final idx = entry.key;
                      final pt = entry.value;
                      final showLabel = r.series.length <= 12 ||
                          idx % 5 == 0 ||
                          idx == r.series.length - 1;
                      return Expanded(
                        child: Tooltip(
                          message:
                              '${pt.label}\nPatients: ${pt.patients}\nTéléconsult.: ${pt.consultations}\nRDV Hôpital: ${pt.hospitalAppointments}',
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.end,
                            children: [
                              Expanded(
                                child: Align(
                                  alignment: Alignment.bottomCenter,
                                  child: Row(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    crossAxisAlignment: CrossAxisAlignment.end,
                                    children: [
                                      _bar(pt.patients / maxVal,
                                          AppColors.primary),
                                      const SizedBox(width: 2),
                                      _bar(pt.consultations / maxVal,
                                          const Color(0xFF0284C7)),
                                      const SizedBox(width: 2),
                                      _bar(pt.hospitalAppointments / maxVal,
                                          const Color(0xFF7C3AED)),
                                    ],
                                  ),
                                ),
                              ),
                              const SizedBox(height: 6),
                              Text(
                                showLabel ? pt.label : '',
                                style: const TextStyle(
                                  fontSize: 10,
                                  color: AppColors.textMuted,
                                ),
                                overflow: TextOverflow.clip,
                                maxLines: 1,
                              ),
                            ],
                          ),
                        ),
                      );
                    }).toList(),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _bar(double ratio, Color color) {
    final clamped = ratio.clamp(0.0, 1.0);
    return FractionallySizedBox(
      heightFactor: clamped == 0 ? 0.03 : clamped,
      child: Container(
        width: 5,
        decoration: BoxDecoration(
          color: clamped == 0 ? AppColors.border : color,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(3)),
        ),
      ),
    );
  }

  Widget _legendDot(Color color, String label) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 10,
          height: 10,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 5),
        Text(label,
            style: const TextStyle(
                fontSize: 12, color: AppColors.textSecondary)),
      ],
    );
  }

  Widget _buildRevenueChartCard(KpiReportModel r) {
    final maxRev =
        r.series.fold<double>(1.0, (m, p) => math.max(m, p.revenue));

    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Courbe des revenus encaissés (FCFA)',
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w800,
              color: AppColors.textPrimary,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            'Total période : ${_fmtFcfa(r.grossRevenueFcfa)} • Commission eDoctor : ${_fmtFcfa(r.commissionFcfa)}',
            style: const TextStyle(
              fontSize: 12,
              color: AppColors.textSecondary,
            ),
          ),
          const SizedBox(height: 18),
          SizedBox(
            height: 210,
            child: r.series.isEmpty
                ? const Center(child: Text('Aucune donnée'))
                : Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: r.series.asMap().entries.map((entry) {
                      final idx = entry.key;
                      final pt = entry.value;
                      final ratio = (pt.revenue / maxRev).clamp(0.0, 1.0);
                      final showLabel = r.series.length <= 12 ||
                          idx % 5 == 0 ||
                          idx == r.series.length - 1;
                      return Expanded(
                        child: Tooltip(
                          message: '${pt.label}\n${_fmtFcfa(pt.revenue)}',
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.end,
                            children: [
                              Expanded(
                                child: Align(
                                  alignment: Alignment.bottomCenter,
                                  child: FractionallySizedBox(
                                    heightFactor: ratio == 0 ? 0.03 : ratio,
                                    child: Container(
                                      width: 10,
                                      decoration: BoxDecoration(
                                        color: ratio == 0
                                            ? AppColors.border
                                            : AppColors.verified,
                                        borderRadius:
                                            const BorderRadius.vertical(
                                          top: Radius.circular(4),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(height: 6),
                              Text(
                                showLabel ? pt.label : '',
                                style: const TextStyle(
                                  fontSize: 10,
                                  color: AppColors.textMuted,
                                ),
                                overflow: TextOverflow.clip,
                                maxLines: 1,
                              ),
                            ],
                          ),
                        ),
                      );
                    }).toList(),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _buildDepartmentsCard(KpiReportModel r) {
    final maxDept = r.topDepartments.fold<int>(
        1, (m, d) => math.max(m, d.total));

    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Services médicaux les plus demandés (Hôpitaux)',
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w800,
              color: AppColors.textPrimary,
            ),
          ),
          const SizedBox(height: 14),
          if (r.topDepartments.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 16),
              child: Text(
                'Aucune réservation hospitalière enregistrée sur cette période.',
                style: TextStyle(color: AppColors.textMuted),
              ),
            )
          else
            ...r.topDepartments.map((d) {
              final ratio = (d.total / maxDept).clamp(0.0, 1.0);
              return Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          d.department,
                          style: const TextStyle(
                            fontWeight: FontWeight.w600,
                            color: AppColors.textPrimary,
                          ),
                        ),
                        Text(
                          '${d.total} RDV',
                          style: const TextStyle(
                            fontWeight: FontWeight.w700,
                            color: AppColors.primary,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    LinearProgressIndicator(
                      value: ratio,
                      minHeight: 8,
                      borderRadius: BorderRadius.circular(6),
                      backgroundColor: AppColors.surfaceDim,
                      color: AppColors.primary,
                    ),
                  ],
                ),
              );
            }),
        ],
      ),
    );
  }
}
