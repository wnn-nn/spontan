import 'package:flutter/material.dart';

import '../core/constants/app_colors.dart';
import '../core/services/api_service.dart';
import '../core/services/auth_storage.dart';
import '../core/services/event_store.dart';
import '../core/services/session_data.dart';
import '../models/app_constants.dart';
import '../models/user_model.dart';
import '../repositories/proposal_repository.dart';
import '../repositories/sponsor_repository.dart';
import 'login_screen.dart';
import 'proposal_screen.dart';
import 'saved_sponsors_screen.dart';

class ProfileScreen extends StatefulWidget {
  final VoidCallback? onOpenProposals;
  final EventStore? events;

  const ProfileScreen({
    super.key,
    this.onOpenProposals,
    this.events,
  });

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  UserModel? _fallbackUser;
  bool _loadingUser = false;
  EventStore? _ownedEvents;

  late final Listenable _combinedListenable = Listenable.merge([
    AuthStorage.currentUser,
    ProposalRepository.instance,
    SponsorRepository.instance,
  ]);

  @override
  void initState() {
    super.initState();
    if (AuthStorage.currentUser.value == null) {
      _loadUserFromStorage();
    }
  }

  @override
  void dispose() {
    _ownedEvents?.dispose();
    super.dispose();
  }

  Future<void> _loadUserFromStorage() async {
    setState(() => _loadingUser = true);
    final u = await AuthStorage.getUser();
    if (mounted) {
      setState(() {
        _fallbackUser = u;
        _loadingUser = false;
      });
    }
  }

  Future<void> _handleRefreshProfile() async {
    final token = AuthStorage.cachedToken;
    final epoch = AuthStorage.sessionEpoch;

    Future<void> refreshUserFromServer() async {
      if (token != null && token.isNotEmpty) {
        try {
          final freshUser = await ApiService.getMe();
          if (AuthStorage.isCurrentSession(epoch: epoch, token: token)) {
            await AuthStorage.saveUser(freshUser);
            if (mounted) {
              setState(() => _fallbackUser = freshUser);
            }
          }
          return;
        } on ApiFailure catch (e) {
          if (e.isStaleSession) return;
          if (e.statusCode == 401 &&
              AuthStorage.isCurrentSession(epoch: epoch, token: token)) {
            AuthStorage.reportExpired(token, epoch: epoch);
            return;
          }
          // Pertahankan identitas lokal saat offline/timeout/5xx
        } catch (_) {}
      }
      final cached = await AuthStorage.getUser();
      if (mounted) {
        setState(() => _fallbackUser = cached);
      }
    }

    await Future.wait([
      refreshUserFromServer(),
      if (token != null && token.isNotEmpty)
        ProposalRepository.instance.refreshProposalStatuses(),
      SponsorRepository.instance.refreshSavedSponsors(),
    ]);
  }

  void _openProposalHistory() {
    if (widget.onOpenProposals != null) {
      widget.onOpenProposals!();
      return;
    }
    final store = widget.events ?? (_ownedEvents ??= EventStore());
    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => ProposalScreen(events: store)),
    );
  }

  Future<void> _handleLogout() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Text('Konfirmasi Logout', style: TextStyle(fontWeight: FontWeight.bold)),
        content: const Text('Apakah Anda yakin ingin keluar dari akun SPONTAN?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Batal', style: TextStyle(color: AppColors.textSecondary)),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.error,
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Keluar'),
          ),
        ],
      ),
    );

    if (confirmed == true && mounted) {
      await SessionData.signOut();
      if (!mounted) return;
      Navigator.pushAndRemoveUntil(
        context,
        MaterialPageRoute(builder: (context) => const LoginScreen()),
        (route) => false,
      );
    }
  }

  Widget _buildAvatar(UserModel? user, String nama) {
    final photoUrl = user?.fotoProfil;
    final initial = user != null && nama.isNotEmpty ? nama[0].toUpperCase() : '?';

    Widget fallbackInitial() => Text(
      initial,
      style: const TextStyle(
        fontSize: 32,
        fontWeight: FontWeight.bold,
        color: Colors.white,
      ),
    );

    return Container(
      width: 76,
      height: 76,
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [AppColors.primary, AppColors.accentIndigo],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        shape: BoxShape.circle,
        boxShadow: [
          BoxShadow(
            color: AppColors.primary.withValues(alpha: 0.3),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      alignment: Alignment.center,
      child: (photoUrl != null &&
              (photoUrl.startsWith('http://') || photoUrl.startsWith('https://')))
          ? Image.network(
              photoUrl,
              width: 76,
              height: 76,
              fit: BoxFit.cover,
              errorBuilder: (_, _, _) => fallbackInitial(),
            )
          : fallbackInitial(),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _combinedListenable,
      builder: (context, _) {
        final user = AuthStorage.currentUser.value ?? _fallbackUser;
        final nama = _loadingUser && user == null
            ? 'Memuat profil...'
            : (user?.nama.isNotEmpty == true ? user!.nama : 'Profil belum tersedia');
        final email = user?.email ?? '-';

        final proposalRepo = ProposalRepository.instance;
        final proposals = proposalRepo.currentItems;
        final activeProposals = proposals
            .where(
              (p) =>
                  p.status.toLowerCase() ==
                      AppConstants.statusProposalPending.toLowerCase() ||
                  p.status.toLowerCase() ==
                      AppConstants.statusProposalAccepted.toLowerCase(),
            )
            .length;

        final String proposalSummaryText;
        if (proposalRepo.isSyncing && proposals.isEmpty) {
          proposalSummaryText = 'Memuat...';
        } else if (proposals.isEmpty) {
          proposalSummaryText = 'Belum ada proposal';
        } else {
          proposalSummaryText = '${proposals.length} Proposal ($activeProposals Aktif)';
        }

        final sponsorRepo = SponsorRepository.instance;
        final savedCount = sponsorRepo.currentSavedCount;
        final String savedSummaryText;
        if (sponsorRepo.isSyncingBookmarks && savedCount == 0) {
          savedSummaryText = 'Memuat...';
        } else if (savedCount == 0) {
          savedSummaryText = 'Belum ada tersimpan';
        } else {
          savedSummaryText = '$savedCount Perusahaan';
        }

        return Scaffold(
          backgroundColor: AppColors.background,
          appBar: AppBar(
            backgroundColor: AppColors.surface,
            elevation: 0,
            surfaceTintColor: Colors.transparent,
            title: const Text(
              'Profil Mahasiswa',
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w800,
                color: AppColors.textPrimary,
              ),
            ),
          ),
          body: RefreshIndicator(
            onRefresh: _handleRefreshProfile,
            color: AppColors.primary,
            child: SingleChildScrollView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.all(18),
              child: Column(
                children: [
                  // Avatar & Info Kartu
                  Container(
                    padding: const EdgeInsets.all(20),
                    decoration: BoxDecoration(
                      color: AppColors.surface,
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: AppColors.border),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.03),
                          blurRadius: 10,
                          offset: const Offset(0, 3),
                        ),
                      ],
                    ),
                    child: Column(
                      children: [
                        _buildAvatar(user, nama),
                        const SizedBox(height: 14),
                        Text(
                          nama,
                          key: const ValueKey('profile-user-nama'),
                          style: const TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w800,
                            color: AppColors.textPrimary,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          email,
                          key: const ValueKey('profile-user-email'),
                          style: const TextStyle(
                            fontSize: 13,
                            color: AppColors.textSecondary,
                          ),
                        ),
                        if (user != null) ...[
                          const SizedBox(height: 12),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 6,
                            ),
                            decoration: BoxDecoration(
                              color: AppColors.primaryLight,
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(
                                  Icons.school_rounded,
                                  color: AppColors.primary,
                                  size: 16,
                                ),
                                const SizedBox(width: 6),
                                Text(
                                  'Universitas Andalas • ID #${user.idUser}',
                                  key: const ValueKey('profile-user-badge'),
                                  style: const TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.bold,
                                    color: AppColors.primaryDark,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: 20),

                  // Rincian Akun & Ringkasan Reaktif
                  Container(
                    decoration: BoxDecoration(
                      color: AppColors.surface,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: AppColors.border),
                    ),
                    child: Column(
                      children: [
                        _buildProfileTile(
                          Icons.badge_outlined,
                          'ID Akun',
                          user != null ? '#${user.idUser}' : '-',
                          valueKey: const ValueKey('profile-tile-id'),
                        ),
                        const Divider(height: 1, color: AppColors.border),
                        _buildProfileTile(
                          Icons.numbers_rounded,
                          'NIM',
                          user?.nim ?? 'Belum dilengkapi',
                          valueKey: const ValueKey('profile-tile-nim'),
                          isMutedValue: user?.nim == null,
                        ),
                        const Divider(height: 1, color: AppColors.border),
                        _buildProfileTile(
                          Icons.menu_book_outlined,
                          'Program Studi',
                          user?.programStudi ?? 'Belum dilengkapi',
                          valueKey: const ValueKey('profile-tile-prodi'),
                          isMutedValue: user?.programStudi == null,
                        ),
                        const Divider(height: 1, color: AppColors.border),
                        _buildProfileTile(
                          Icons.school_outlined,
                          'Institusi',
                          'Universitas Andalas',
                        ),
                        const Divider(height: 1, color: AppColors.border),
                        _buildProfileTile(
                          Icons.person_outline_rounded,
                          'Peran Pengguna',
                          'Mahasiswa / Panitia Event',
                        ),
                        const Divider(height: 1, color: AppColors.border),
                        _buildProfileTile(
                          Icons.description_outlined,
                          'Riwayat Proposal',
                          proposalSummaryText,
                          valueKey: const ValueKey('profile-tile-proposals'),
                          onTap: _openProposalHistory,
                        ),
                        const Divider(height: 1, color: AppColors.border),
                        _buildProfileTile(
                          Icons.bookmark_border_rounded,
                          'Sponsor Sasaran Tersimpan',
                          savedSummaryText,
                          valueKey: const ValueKey('profile-tile-bookmarks'),
                          onTap: () async {
                            await Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (_) => const SavedSponsorsScreen(),
                              ),
                            );
                          },
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 24),

                  // Tombol Logout
                  SizedBox(
                    width: double.infinity,
                    height: 48,
                    child: OutlinedButton.icon(
                      key: const ValueKey('profile-logout-button'),
                      onPressed: _handleLogout,
                      icon: const Icon(Icons.logout_rounded, color: AppColors.error, size: 18),
                      label: const Text(
                        'Keluar dari Akun',
                        style: TextStyle(
                          color: AppColors.error,
                          fontWeight: FontWeight.bold,
                          fontSize: 14,
                        ),
                      ),
                      style: OutlinedButton.styleFrom(
                        side: const BorderSide(color: AppColors.error),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildProfileTile(
    IconData icon,
    String title,
    String value, {
    Key? valueKey,
    bool isMutedValue = false,
    VoidCallback? onTap,
  }) {
    final content = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      child: Row(
        children: [
          Icon(icon, size: 20, color: AppColors.textSecondary),
          const SizedBox(width: 14),
          Expanded(
            child: Text(
              title,
              style: const TextStyle(
                fontSize: 13,
                color: AppColors.textSecondary,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
          Flexible(
            child: Text(
              value,
              key: valueKey,
              textAlign: TextAlign.end,
              style: TextStyle(
                fontSize: 13,
                fontWeight: isMutedValue ? FontWeight.w500 : FontWeight.bold,
                fontStyle: isMutedValue ? FontStyle.italic : FontStyle.normal,
                color: onTap != null
                    ? AppColors.primary
                    : (isMutedValue ? AppColors.textMuted : AppColors.textPrimary),
              ),
            ),
          ),
          if (onTap != null) ...[
            const SizedBox(width: 6),
            const Icon(Icons.chevron_right_rounded, size: 18, color: AppColors.primary),
          ],
        ],
      ),
    );

    if (onTap != null) {
      return InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: content,
      );
    }
    return content;
  }
}
