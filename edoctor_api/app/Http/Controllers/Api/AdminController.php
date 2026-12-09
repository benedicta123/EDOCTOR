<?php

namespace App\Http\Controllers\Api;

use App\Http\Controllers\Controller;
use App\Models\Claim;
use App\Models\Consultation;
use App\Models\Hospital;
use App\Models\HospitalAppointment;
use App\Models\Order;
use App\Models\Payment;
use App\Models\Pharmacy;
use App\Models\Prescription;
use App\Models\User;
use App\Services\NotificationService;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Storage;
use Illuminate\Support\Str;

class AdminController extends Controller
{
    /**
     * Vérifie que l'utilisateur est un Super-Admin de la plateforme.
     */
    protected function ensureSuperAdmin(Request $request): void
    {
        $user = $request->user();
        abort_if(! $user || ! $user->isAdmin() || $user->hospital_id !== null, 403, "Accès réservé aux super-administrateurs de la plateforme eDoctor.");
    }

    /**
     * GET /api/admin/overview
     * Statistiques nationales consolidées : consultations, ordonnances, chiffre d'affaires, établissements, utilisateurs.
     */
    public function overview(Request $request)
    {
        $this->ensureSuperAdmin($request);

        // 1. Consultations
        $consultationsTotal = Consultation::count();
        $consultationsCompleted = Consultation::where('status', 'terminee')->count();
        $consultationsInProgress = Consultation::where('status', 'en_cours')->count();
        $consultationsPending = Consultation::where('status', 'en_attente')->count();
        $consultationsCancelled = Consultation::where('status', 'annulee')->count();

        // 2. Ordonnances
        $prescriptionsTotal = Prescription::count();

        // 3. Chiffre d'Affaires global & paiements
        $completedPaymentsSum = (float) Payment::where('status', 'completed')->sum('amount');
        $completedOrdersSum = (float) Order::whereIn('status', ['terminee', 'recuperee', 'en_livraison', 'prete'])->sum('total_amount');
        $totalRevenue = max($completedPaymentsSum, $completedOrdersSum);

        $paymentsByMethod = Payment::select('method', DB::raw('count(*) as count'), DB::raw('sum(amount) as total_amount'))
            ->groupBy('method')
            ->get();

        // 4. Établissements Hospitaliers
        $hospitalsTotal = Hospital::count();
        $hospitalsPending = Hospital::where('status', 'en_attente')->count();
        $hospitalsVerified = Hospital::where('status', 'verifie')->count();
        $hospitalsRejected = Hospital::where('status', 'rejete')->count();
        $hospitalsSuspended = Hospital::where('status', 'suspendu')->count();

        // 5. Pharmacies & Officines
        $pharmaciesTotal = Pharmacy::count();
        $pharmaciesPending = Pharmacy::where('status', 'en_attente')->count();
        $pharmaciesVerified = Pharmacy::where('status', 'verifie')->count();
        $pharmaciesRejected = Pharmacy::where('status', 'rejete')->count();
        $pharmaciesSuspended = Pharmacy::where('status', 'suspendu')->count();

        // 6. Utilisateurs & Soignants
        $usersTotal = User::count();
        $patientsCount = User::where('role', 'patient')->count();
        $doctorsCount = User::where('role', 'doctor')->count();
        $pharmacistsCount = User::where('role', 'pharmacist')->count();
        $nursesCount = User::where('role', 'nurse')->count();
        $adminsCount = User::where('role', 'admin')->count();
        $suspendedUsersCount = User::where('is_suspended', true)->count();

        // 7. Réclamations & Litiges
        $claimsTotal = Claim::count();
        $claimsOpen = Claim::where('status', 'ouvert')->count();
        $claimsInProgress = Claim::where('status', 'en_cours')->count();
        $claimsResolved = Claim::where('status', 'resolu')->count();

        // 8. Événements récents pour le flux en temps réel
        $recentConsultations = Consultation::with(['patient:id,name,phone', 'doctor:id,name,specialty'])
            ->latest()
            ->take(5)
            ->get();

        $recentHospitalsPending = Hospital::where('status', 'en_attente')
            ->latest()
            ->take(5)
            ->get();

        $recentPharmaciesPending = Pharmacy::where('status', 'en_attente')
            ->with('owner:id,name,email,phone')
            ->latest()
            ->take(5)
            ->get();

        return response()->json([
            'metrics' => [
                'consultations' => [
                    'total' => $consultationsTotal,
                    'completed' => $consultationsCompleted,
                    'in_progress' => $consultationsInProgress,
                    'pending' => $consultationsPending,
                    'cancelled' => $consultationsCancelled,
                ],
                'prescriptions' => [
                    'total' => $prescriptionsTotal,
                ],
                'revenue' => [
                    'total_fcfa' => $totalRevenue,
                    'payments_sum' => $completedPaymentsSum,
                    'orders_sum' => $completedOrdersSum,
                    'by_method' => $paymentsByMethod,
                ],
                'hospitals' => [
                    'total' => $hospitalsTotal,
                    'pending' => $hospitalsPending,
                    'verified' => $hospitalsVerified,
                    'rejected' => $hospitalsRejected,
                    'suspended' => $hospitalsSuspended,
                ],
                'pharmacies' => [
                    'total' => $pharmaciesTotal,
                    'pending' => $pharmaciesPending,
                    'verified' => $pharmaciesVerified,
                    'rejected' => $pharmaciesRejected,
                    'suspended' => $pharmaciesSuspended,
                ],
                'users' => [
                    'total' => $usersTotal,
                    'patients' => $patientsCount,
                    'doctors' => $doctorsCount,
                    'pharmacists' => $pharmacistsCount,
                    'nurses' => $nursesCount,
                    'admins' => $adminsCount,
                    'suspended' => $suspendedUsersCount,
                ],
                'claims' => [
                    'total' => $claimsTotal,
                    'open' => $claimsOpen,
                    'in_progress' => $claimsInProgress,
                    'resolved' => $claimsResolved,
                ],
            ],
            'recent' => [
                'consultations' => $recentConsultations,
                'pending_hospitals' => $recentHospitalsPending,
                'pending_pharmacies' => $recentPharmaciesPending,
            ],
        ]);
    }

    /**
     * GET /api/admin/kpi-report?period=week|month|year
     * Rapport KPI détaillé et séries chronologiques pour le pilotage de la croissance eDoctor.
     */
    public function kpiReport(Request $request)
    {
        $this->ensureSuperAdmin($request);

        $period = $request->query('period', 'month');
        if (! in_array($period, ['week', 'month', 'year'], true)) {
            $period = 'month';
        }

        $now = now();
        if ($period === 'week') {
            $start = $now->copy()->subDays(6)->startOfDay();
            $prevStart = $start->copy()->subDays(7);
            $prevEnd = $start->copy()->subSecond();
            $buckets = 7;
            $step = 'day';
        } elseif ($period === 'year') {
            $start = $now->copy()->subMonths(11)->startOfMonth();
            $prevStart = $start->copy()->subMonths(12);
            $prevEnd = $start->copy()->subSecond();
            $buckets = 12;
            $step = 'month';
        } else {
            $start = $now->copy()->subDays(29)->startOfDay();
            $prevStart = $start->copy()->subDays(30);
            $prevEnd = $start->copy()->subSecond();
            $buckets = 30;
            $step = 'day';
        }

        $growthPct = static function (float|int $curr, float|int $prev): float {
            if ($prev <= 0) {
                return $curr > 0 ? 100.0 : 0.0;
            }
            return round((($curr - $prev) / $prev) * 100, 1);
        };

        // 1. Nouveaux patients
        $newPatients = User::where('role', 'patient')->whereBetween('created_at', [$start, $now])->count();
        $prevPatients = User::where('role', 'patient')->whereBetween('created_at', [$prevStart, $prevEnd])->count();

        // 2. Téléconsultations & Taux de prise en charge
        $consultationsTotal = Consultation::whereBetween('created_at', [$start, $now])->count();
        $prevConsultationsTotal = Consultation::whereBetween('created_at', [$prevStart, $prevEnd])->count();
        $consultationsDone = Consultation::whereBetween('created_at', [$start, $now])->where('status', 'terminee')->count();
        $consultationsHandled = Consultation::whereBetween('created_at', [$start, $now])
            ->whereIn('status', ['en_cours', 'terminee'])
            ->count();
        $pickupRate = $consultationsTotal > 0 ? round(($consultationsHandled / $consultationsTotal) * 100, 1) : 0.0;

        // 3. Rendez-vous physiques hôpital & Taux de présence
        $apptTotal = HospitalAppointment::whereBetween('created_at', [$start, $now])->count();
        $prevApptTotal = HospitalAppointment::whereBetween('created_at', [$prevStart, $prevEnd])->count();
        $apptHonored = HospitalAppointment::whereBetween('created_at', [$start, $now])
            ->whereIn('status', ['en_attente', 'en_consultation', 'termine'])
            ->count();
        $apptMissed = HospitalAppointment::whereBetween('created_at', [$start, $now])
            ->where('status', 'rate')
            ->count();
        $attendanceRate = $apptTotal > 0 ? round(($apptHonored / $apptTotal) * 100, 1) : 0.0;

        // 4. Ordonnances & Commandes Pharmacie (Taux de conversion)
        $prescriptionsCount = Prescription::whereBetween('created_at', [$start, $now])->count();
        $ordersCount = Order::whereBetween('created_at', [$start, $now])->count();
        $prevOrdersCount = Order::whereBetween('created_at', [$prevStart, $prevEnd])->count();
        $rxToOrderRate = $prescriptionsCount > 0 ? round(($ordersCount / $prescriptionsCount) * 100, 1) : 0.0;

        // 5. Revenus & Commissions eDoctor (10%)
        $paymentsRevenue = (float) Payment::whereBetween('created_at', [$start, $now])
            ->whereIn('status', ['confirme', 'completed', 'paye'])
            ->sum('amount');
        $ordersRevenue = (float) Order::whereBetween('created_at', [$start, $now])
            ->whereIn('status', ['terminee', 'recuperee', 'en_livraison', 'prete', 'payee'])
            ->sum('total_amount');
        $grossRevenue = $paymentsRevenue > 0 ? $paymentsRevenue : $ordersRevenue;

        $prevPaymentsRevenue = (float) Payment::whereBetween('created_at', [$prevStart, $prevEnd])
            ->whereIn('status', ['confirme', 'completed', 'paye'])
            ->sum('amount');
        $prevOrdersRevenue = (float) Order::whereBetween('created_at', [$prevStart, $prevEnd])
            ->whereIn('status', ['terminee', 'recuperee', 'en_livraison', 'prete', 'payee'])
            ->sum('total_amount');
        $prevGrossRevenue = $prevPaymentsRevenue > 0 ? $prevPaymentsRevenue : $prevOrdersRevenue;

        $edoctorCommission = (float) Payment::whereBetween('created_at', [$start, $now])
            ->whereIn('status', ['confirme', 'completed', 'paye'])
            ->sum('edoctor_fee');
        if ($edoctorCommission <= 0 && $grossRevenue > 0) {
            $edoctorCommission = round($grossRevenue * 0.10, 0);
        }

        // 6. Réclamations & Résolution
        $claimsTotal = Claim::whereBetween('created_at', [$start, $now])->count();
        $claimsResolved = Claim::whereBetween('created_at', [$start, $now])->where('status', 'resolu')->count();
        $claimResolutionRate = $claimsTotal > 0 ? round(($claimsResolved / $claimsTotal) * 100, 1) : 100.0;

        // 7. Séries chronologiques pour les graphiques
        $series = [];
        for ($i = 0; $i < $buckets; $i++) {
            if ($step === 'month') {
                $bStart = $start->copy()->addMonths($i)->startOfMonth();
                $bEnd = $bStart->copy()->endOfMonth();
                $label = $bStart->format('m/Y');
            } else {
                $bStart = $start->copy()->addDays($i)->startOfDay();
                $bEnd = $bStart->copy()->endOfDay();
                $label = $bStart->format('d/m');
            }

            $bPatients = User::where('role', 'patient')->whereBetween('created_at', [$bStart, $bEnd])->count();
            $bConsults = Consultation::whereBetween('created_at', [$bStart, $bEnd])->count();
            $bAppts = HospitalAppointment::whereBetween('created_at', [$bStart, $bEnd])->count();
            $bOrders = Order::whereBetween('created_at', [$bStart, $bEnd])->count();
            $bPay = (float) Payment::whereBetween('created_at', [$bStart, $bEnd])
                ->whereIn('status', ['confirme', 'completed', 'paye'])
                ->sum('amount');
            $bOrdRev = (float) Order::whereBetween('created_at', [$bStart, $bEnd])
                ->whereIn('status', ['terminee', 'recuperee', 'en_livraison', 'prete', 'payee'])
                ->sum('total_amount');

            $series[] = [
                'label' => $label,
                'patients' => $bPatients,
                'consultations' => $bConsults,
                'hospital_appointments' => $bAppts,
                'orders' => $bOrders,
                'revenue' => $bPay > 0 ? $bPay : $bOrdRev,
            ];
        }

        // 8. Top services hospitaliers demandés
        $topDepartments = HospitalAppointment::whereBetween('created_at', [$start, $now])
            ->select('department', DB::raw('count(*) as total'))
            ->groupBy('department')
            ->orderByDesc('total')
            ->take(6)
            ->get();

        return response()->json([
            'period' => $period,
            'range' => [
                'start' => $start->toDateString(),
                'end' => $now->toDateString(),
            ],
            'kpis' => [
                'new_patients' => [
                    'value' => $newPatients,
                    'previous' => $prevPatients,
                    'growth_pct' => $growthPct($newPatients, $prevPatients),
                ],
                'consultations' => [
                    'total' => $consultationsTotal,
                    'previous' => $prevConsultationsTotal,
                    'completed' => $consultationsDone,
                    'pickup_rate' => $pickupRate,
                    'growth_pct' => $growthPct($consultationsTotal, $prevConsultationsTotal),
                ],
                'hospital_appointments' => [
                    'total' => $apptTotal,
                    'previous' => $prevApptTotal,
                    'honored' => $apptHonored,
                    'missed' => $apptMissed,
                    'attendance_rate' => $attendanceRate,
                    'growth_pct' => $growthPct($apptTotal, $prevApptTotal),
                ],
                'pharmacy' => [
                    'prescriptions' => $prescriptionsCount,
                    'orders' => $ordersCount,
                    'previous_orders' => $prevOrdersCount,
                    'conversion_rate' => $rxToOrderRate,
                    'growth_pct' => $growthPct($ordersCount, $prevOrdersCount),
                ],
                'revenue' => [
                    'gross_fcfa' => $grossRevenue,
                    'previous_fcfa' => $prevGrossRevenue,
                    'commission_fcfa' => $edoctorCommission,
                    'growth_pct' => $growthPct($grossRevenue, $prevGrossRevenue),
                ],
                'claims' => [
                    'total' => $claimsTotal,
                    'resolved' => $claimsResolved,
                    'resolution_rate' => $claimResolutionRate,
                ],
            ],
            'series' => $series,
            'top_departments' => $topDepartments,
        ]);
    }

    // ==========================================
    // MODULE HÔPITAUX PARTENAIRES & HOMOLOGATION
    // ==========================================

    /**
     * GET /api/admin/hospitals
     */
    public function hospitals(Request $request)
    {
        $this->ensureSuperAdmin($request);

        $query = Hospital::withCount(['doctors', 'staff'])
            ->with('admins:id,name,email,phone,hospital_id');

        if ($request->filled('status') && $request->status !== 'tous') {
            $query->where('status', $request->status);
        }

        if ($request->filled('search')) {
            $search = $request->search;
            $query->where(function ($q) use ($search) {
                $q->where('name', 'like', "%{$search}%")
                    ->orWhere('address', 'like', "%{$search}%")
                    ->orWhere('license_number', 'like', "%{$search}%")
                    ->orWhere('official_email', 'like', "%{$search}%")
                    ->orWhere('tax_number', 'like', "%{$search}%");
            });
        }

        $hospitals = $query->latest()->get();

        return response()->json($hospitals);
    }

    /**
     * POST /api/admin/hospitals/{hospital}/verify
     */
    public function verifyHospital(Request $request, Hospital $hospital)
    {
        $this->ensureSuperAdmin($request);

        $hospital->update([
            'status' => 'verifie',
            'verified_at' => now(),
            'rejected_reason' => null,
        ]);

        foreach ($hospital->admins as $admin) {
            NotificationService::send(
                $admin,
                'hospital_verified',
                "Votre hôpital est désormais certifié et homologué par eDoctor. Vous pouvez dès à présent démarrer vos activités médicales et accueillir vos patients en toute conformité."
            );
        }

        return response()->json([
            'message' => "L'établissement {$hospital->name} a été homologué avec succès.",
            'hospital' => $hospital->fresh(),
        ]);
    }

    /**
     * POST /api/admin/hospitals/{hospital}/reject
     */
    public function rejectHospital(Request $request, Hospital $hospital)
    {
        $this->ensureSuperAdmin($request);

        $validated = $request->validate([
            'reason' => ['required', 'string', 'max:1000'],
        ]);

        $hospital->update([
            'status' => 'rejete',
            'rejected_reason' => $validated['reason'],
        ]);

        foreach ($hospital->admins as $admin) {
            NotificationService::send(
                $admin,
                'hospital_rejected',
                "Le dossier d'homologation pour {$hospital->name} a été rejeté : {$validated['reason']}"
            );
        }

        return response()->json([
            'message' => "L'établissement {$hospital->name} a été rejeté.",
            'hospital' => $hospital->fresh(),
        ]);
    }

    /**
     * POST /api/admin/hospitals/{hospital}/suspend
     */
    public function suspendHospital(Request $request, Hospital $hospital)
    {
        $this->ensureSuperAdmin($request);

        $validated = $request->validate([
            'reason' => ['required', 'string', 'max:1000'],
        ]);

        $hospital->update([
            'status' => 'suspendu',
            'rejected_reason' => $validated['reason'],
        ]);

        foreach ($hospital->admins as $admin) {
            NotificationService::send(
                $admin,
                'hospital_suspended',
                "Alerte réglementaire : Les activités de {$hospital->name} ont été suspendues : {$validated['reason']}"
            );
        }

        return response()->json([
            'message' => "L'établissement {$hospital->name} a été suspendu.",
            'hospital' => $hospital->fresh(),
        ]);
    }

    /**
     * POST /api/admin/hospitals/{hospital}/reactivate
     */
    public function reactivateHospital(Request $request, Hospital $hospital)
    {
        $this->ensureSuperAdmin($request);

        $hospital->update([
            'status' => 'verifie',
            'rejected_reason' => null,
        ]);

        return response()->json([
            'message' => "L'établissement {$hospital->name} a été réactivé avec succès.",
            'hospital' => $hospital->fresh(),
        ]);
    }

    // ==========================================
    // MODULE PHARMACIES & LICENCE D'OFFICINE
    // ==========================================

    /**
     * GET /api/admin/pharmacies
     */
    public function pharmacies(Request $request)
    {
        $this->ensureSuperAdmin($request);

        $query = Pharmacy::with(['owner:id,name,email,phone,license_number', 'stocks']);

        if ($request->filled('status') && $request->status !== 'tous') {
            $status = strtolower(trim($request->status));
            $query->whereRaw('LOWER(status) = ?', [$status]);
        }

        if ($request->filled('search')) {
            $search = strtolower(trim($request->search));
            $query->where(function ($q) use ($search) {
                $q->whereRaw('LOWER(name) LIKE ?', ["%{$search}%"])
                    ->orWhereRaw('LOWER(address) LIKE ?', ["%{$search}%"])
                    ->orWhereRaw('LOWER(reference_id) LIKE ?', ["%{$search}%"])
                    ->orWhereRaw('LOWER(license_number) LIKE ?', ["%{$search}%"])
                    ->orWhereRaw('LOWER(order_number) LIKE ?', ["%{$search}%"])
                    ->orWhereRaw('LOWER(official_email) LIKE ?', ["%{$search}%"]);
            });
        }

        $perPage = min(100, max(5, (int) $request->input('per_page', 10)));
        $pharmacies = $query->latest()->paginate($perPage);

        return response()->json($pharmacies);
    }

    /**
     * POST /api/admin/pharmacies/{pharmacy}/verify
     */
    public function verifyPharmacy(Request $request, Pharmacy $pharmacy)
    {
        $this->ensureSuperAdmin($request);

        $pharmacy->update([
            'status' => 'verifie',
            'verified_at' => now(),
            'rejected_reason' => null,
        ]);

        if ($pharmacy->owner) {
            NotificationService::send(
                $pharmacy->owner,
                'pharmacy_verified',
                "Félicitations ! L'officine {$pharmacy->name} est officiellement homologuée sur la plateforme eDoctor."
            );
        }

        return response()->json([
            'message' => "L'officine {$pharmacy->name} a été validée avec succès.",
            'pharmacy' => $pharmacy->fresh(['owner']),
        ]);
    }

    /**
     * POST /api/admin/pharmacies/{pharmacy}/reject
     */
    public function rejectPharmacy(Request $request, Pharmacy $pharmacy)
    {
        $this->ensureSuperAdmin($request);

        $validated = $request->validate([
            'reason' => ['required', 'string', 'max:1000'],
        ]);

        $pharmacy->update([
            'status' => 'rejete',
            'rejected_reason' => $validated['reason'],
        ]);

        if ($pharmacy->owner) {
            NotificationService::send(
                $pharmacy->owner,
                'pharmacy_rejected',
                "Votre demande d'agrément pour {$pharmacy->name} a été rejetée : {$validated['reason']}"
            );
        }

        return response()->json([
            'message' => "L'officine {$pharmacy->name} a été rejetée.",
            'pharmacy' => $pharmacy->fresh(['owner']),
        ]);
    }

    /**
     * POST /api/admin/pharmacies/{pharmacy}/suspend
     */
    public function suspendPharmacy(Request $request, Pharmacy $pharmacy)
    {
        $this->ensureSuperAdmin($request);

        $validated = $request->validate([
            'reason' => ['required', 'string', 'max:1000'],
        ]);

        $pharmacy->update([
            'status' => 'suspendu',
            'rejected_reason' => $validated['reason'],
        ]);

        if ($pharmacy->owner) {
            NotificationService::send(
                $pharmacy->owner,
                'pharmacy_suspended',
                "Alerte réglementaire : Votre officine {$pharmacy->name} a été suspendue : {$validated['reason']}"
            );
        }

        return response()->json([
            'message' => "L'officine {$pharmacy->name} a été suspendue.",
            'pharmacy' => $pharmacy->fresh(['owner']),
        ]);
    }

    /**
     * POST /api/admin/pharmacies/{pharmacy}/reactivate
     */
    public function reactivatePharmacy(Request $request, Pharmacy $pharmacy)
    {
        $this->ensureSuperAdmin($request);

        $pharmacy->update([
            'status' => 'verifie',
            'rejected_reason' => null,
        ]);

        return response()->json([
            'message' => "L'officine {$pharmacy->name} a été réactivée avec succès.",
            'pharmacy' => $pharmacy->fresh(['owner']),
        ]);
    }

    // ==========================================
    // MODULE GESTION DES UTILISATEURS & MODÉRATION
    // ==========================================

    /**
     * GET /api/admin/users
     */
    public function users(Request $request)
    {
        $this->ensureSuperAdmin($request);

        $query = User::with(['hospital:id,name', 'pharmacy:id,name,owner_id']);

        if ($request->filled('role') && $request->role !== 'tous') {
            $role = strtolower(trim($request->role));
            if ($role === 'admin') {
                $query->whereIn(DB::raw('LOWER(role)'), ['admin', 'superadmin', 'hospital_admin']);
            } else {
                $query->whereRaw('LOWER(role) = ?', [$role]);
            }
        }

        if ($request->filled('status') && $request->status !== 'tous') {
            if ($request->status === 'suspendu') {
                $query->where('is_suspended', true);
            } elseif ($request->status === 'actif') {
                $query->where('is_suspended', false);
            }
        }

        if ($request->filled('search')) {
            $search = strtolower(trim($request->search));
            $query->where(function ($q) use ($search) {
                $q->whereRaw('LOWER(name) LIKE ?', ["%{$search}%"])
                    ->orWhereRaw('LOWER(email) LIKE ?', ["%{$search}%"])
                    ->orWhereRaw('LOWER(phone) LIKE ?', ["%{$search}%"])
                    ->orWhereRaw('LOWER(license_number) LIKE ?', ["%{$search}%"]);
            });
        }

        $perPage = min(100, max(5, (int) $request->input('per_page', 15)));
        $users = $query->latest()->paginate($perPage);

        return response()->json($users);
    }

    /**
     * POST /api/admin/users/{user}/suspend
     */
    public function suspendUser(Request $request, User $user)
    {
        $this->ensureSuperAdmin($request);

        if ($user->id === $request->user()->id) {
            return response()->json([
                'message' => "Vous ne pouvez pas suspendre votre propre compte super-administrateur.",
            ], 422);
        }

        $validated = $request->validate([
            'reason' => ['required', 'string', 'max:1000'],
        ]);

        $user->update([
            'is_suspended' => true,
            'suspension_reason' => $validated['reason'],
            'suspended_at' => now(),
        ]);

        // Révocation de tous les jetons actifs
        $user->tokens()->delete();

        NotificationService::send(
            $user,
            'account_suspended',
            "Votre compte eDoctor a été suspendu pour le motif suivant : {$validated['reason']}"
        );

        return response()->json([
            'message' => "Le compte de {$user->name} a été suspendu.",
            'user' => $user->fresh(),
        ]);
    }

    /**
     * POST /api/admin/users/{user}/reactivate
     */
    public function reactivateUser(Request $request, User $user)
    {
        $this->ensureSuperAdmin($request);

        $user->update([
            'is_suspended' => false,
            'suspension_reason' => null,
            'suspended_at' => null,
        ]);

        NotificationService::send(
            $user,
            'account_reactivated',
            "Votre compte eDoctor a été réactivé. Vous pouvez de nouveau vous connecter."
        );

        return response()->json([
            'message' => "Le compte de {$user->name} a été réactivé avec succès.",
            'user' => $user->fresh(),
        ]);
    }

    // ==========================================
    // MODULE JOURNAL DES RÉCLAMATIONS & LITIGES
    // ==========================================

    /**
     * GET /api/admin/claims
     */
    public function claims(Request $request)
    {
        $this->ensureSuperAdmin($request);

        $query = Claim::with(['user:id,name,email,phone,role', 'resolver:id,name']);

        if ($request->filled('status') && $request->status !== 'tous') {
            $query->where('status', $request->status);
        }

        if ($request->filled('priority') && $request->priority !== 'tous') {
            $query->where('priority', $request->priority);
        }

        if ($request->filled('category') && $request->category !== 'tous') {
            $query->where('category', $request->category);
        }

        if ($request->filled('search')) {
            $search = $request->search;
            $query->where(function ($q) use ($search) {
                $q->where('reference_id', 'like', "%{$search}%")
                    ->orWhere('subject', 'like', "%{$search}%")
                    ->orWhere('description', 'like', "%{$search}%")
                    ->orWhereHas('user', function ($uq) use ($search) {
                        $uq->where('name', 'like', "%{$search}%")
                            ->orWhere('email', 'like', "%{$search}%");
                    });
            });
        }

        $claims = $query->latest()->get();

        return response()->json($claims);
    }

    /**
     * POST /api/admin/claims
     * Création d'une réclamation (par un patient, médecin ou admin).
     */
    public function storeClaim(Request $request)
    {
        $validated = $request->validate([
            'subject' => ['required', 'string', 'max:255'],
            'description' => ['required', 'string'],
            'category' => ['required', 'string', 'max:60'],
            'priority' => ['nullable', 'string', 'in:faible,normale,haute,urgente'],
            'target_type' => ['nullable', 'string', 'max:50'],
            'target_id' => ['nullable', 'integer'],
        ]);

        $referenceId = 'REC-2026-' . strtoupper(Str::random(5));

        $claim = Claim::create([
            'reference_id' => $referenceId,
            'user_id' => $request->user()->id,
            'target_type' => $validated['target_type'] ?? 'platform',
            'target_id' => $validated['target_id'] ?? null,
            'category' => $validated['category'],
            'priority' => $validated['priority'] ?? 'normale',
            'subject' => $validated['subject'],
            'description' => $validated['description'],
            'status' => 'ouvert',
        ]);

        return response()->json([
            'message' => 'Réclamation enregistrée avec succès.',
            'claim' => $claim->load('user:id,name,email,role'),
        ], 201);
    }

    /**
     * POST /api/admin/claims/{claim}/resolve
     */
    public function resolveClaim(Request $request, Claim $claim)
    {
        $this->ensureSuperAdmin($request);

        $validated = $request->validate([
            'notes' => ['required', 'string', 'max:2000'],
        ]);

        $claim->update([
            'status' => 'resolu',
            'resolution_notes' => $validated['notes'],
            'resolved_by' => $request->user()->id,
            'resolved_at' => now(),
        ]);

        if ($claim->user) {
            NotificationService::send(
                $claim->user,
                'claim_resolved',
                "Votre réclamation {$claim->reference_id} a été traitée et résolue par nos services : {$validated['notes']}"
            );
        }

        return response()->json([
            'message' => "La réclamation {$claim->reference_id} a été marquée comme résolue.",
            'claim' => $claim->fresh(['user', 'resolver']),
        ]);
    }

    /**
     * POST /api/admin/claims/{claim}/status
     */
    public function updateClaimStatus(Request $request, Claim $claim)
    {
        $this->ensureSuperAdmin($request);

        $validated = $request->validate([
            'status' => ['required', 'string', 'in:ouvert,en_cours,resolu,rejete'],
            'notes' => ['nullable', 'string', 'max:2000'],
        ]);

        $data = ['status' => $validated['status']];
        if (! empty($validated['notes'])) {
            $data['resolution_notes'] = $validated['notes'];
        }
        if ($validated['status'] === 'resolu') {
            $data['resolved_by'] = $request->user()->id;
            $data['resolved_at'] = now();
        }

        $claim->update($data);

        return response()->json([
            'message' => "Statut de la réclamation {$claim->reference_id} mis à jour.",
            'claim' => $claim->fresh(['user', 'resolver']),
        ]);
    }

    /**
     * GET /api/admin/hospitals/{hospital}/document
     * Retourne la pièce justificative réelle soumise par l'établissement hospitalier.
     */
    public function hospitalDocument(Request $request, Hospital $hospital)
    {
        $this->ensureSuperAdmin($request);

        return $this->serveStoredDocument(
            $hospital->license_document_path,
            'agrement_' . Str::slug($hospital->name)
        );
    }

    /**
     * GET /api/admin/pharmacies/{pharmacy}/documents/{docKey}
     * Retourne la pièce justificative réelle soumise par la pharmacie (par clé ou index).
     */
    public function pharmacyDocument(Request $request, Pharmacy $pharmacy, string $docKey)
    {
        $this->ensureSuperAdmin($request);

        $docs = $pharmacy->documents;
        if (! is_array($docs) || empty($docs)) {
            return response()->json([
                'message' => "Aucune pièce justificative n'a été soumise par cette officine.",
            ], 404);
        }

        $entry = null;
        if (array_key_exists($docKey, $docs)) {
            $entry = $docs[$docKey];
        } elseif (is_numeric($docKey) && isset($docs[(int) $docKey])) {
            $entry = $docs[(int) $docKey];
        } else {
            // Recherche alternative si la clé est stockée à l'intérieur d'un élément
            foreach ($docs as $item) {
                if (is_array($item) && ($item['key'] ?? null) === $docKey) {
                    $entry = $item;
                    break;
                }
            }
        }

        if (! $entry) {
            return response()->json([
                'message' => "La pièce demandée ({$docKey}) n'a pas été jointe au dossier.",
            ], 404);
        }

        $path = is_array($entry) ? ($entry['path'] ?? null) : (is_string($entry) ? $entry : null);
        $name = is_array($entry) ? ($entry['name'] ?? null) : (is_string($entry) ? basename($entry) : null);

        return $this->serveStoredDocument($path, $name);
    }

    /**
     * Diffuse de manière sécurisée un fichier justificatif stocké sur disque public ou local.
     */
    protected function serveStoredDocument(?string $path, ?string $fallbackName = null)
    {
        if (empty($path) || str_contains($path, '..')) {
            return response()->json([
                'message' => "Aucun fichier physique n'est associé à cette pièce justificative.",
            ], 404);
        }

        $cleanPath = ltrim($path, '/');
        if (str_starts_with($cleanPath, 'http://') || str_starts_with($cleanPath, 'https://')) {
            $parsed = parse_url($cleanPath, PHP_URL_PATH);
            if ($parsed) {
                $cleanPath = ltrim($parsed, '/');
            }
        }
        if (str_starts_with($cleanPath, 'storage/')) {
            $cleanPath = substr($cleanPath, strlen('storage/'));
        }
        if (str_starts_with($cleanPath, 'public/')) {
            $cleanPath = substr($cleanPath, strlen('public/'));
        }

        $baseName = basename($cleanPath);
        $candidates = array_unique(array_filter([
            $cleanPath,
            'hospital_documents/' . $baseName,
            'pharmacy_documents/' . $baseName,
            'documents/' . $baseName,
            'documents/homologations/' . $baseName,
        ]));

        foreach (['public', 'local'] as $disk) {
            foreach ($candidates as $candidate) {
                if (Storage::disk($disk)->exists($candidate)) {
                    $fullPath = Storage::disk($disk)->path($candidate);
                    $mimeType = Storage::disk($disk)->mimeType($candidate) ?: 'application/octet-stream';

                    $ext = pathinfo($candidate, PATHINFO_EXTENSION);
                    $fileName = $fallbackName ?: basename($candidate);
                    if ($ext && ! str_ends_with(strtolower($fileName), '.' . strtolower($ext))) {
                        $fileName .= '.' . $ext;
                    }

                    return response()->file($fullPath, [
                        'Content-Type' => $mimeType,
                        'Content-Disposition' => 'inline; filename="' . addslashes($fileName) . '"',
                        'X-Content-Type-Options' => 'nosniff',
                        'Cache-Control' => 'private, max-age=300',
                        'Access-Control-Allow-Origin' => '*',
                        'Access-Control-Allow-Methods' => 'GET, OPTIONS',
                        'Access-Control-Allow-Headers' => 'Authorization, Content-Type, Accept, X-Requested-With',
                        'Access-Control-Expose-Headers' => 'Content-Disposition, Content-Type, Content-Length',
                    ]);
                }
            }
        }

        return response()->json([
            'message' => "Le fichier justificatif ({$cleanPath}) est introuvable sur le serveur.",
        ], 404);
    }
}
