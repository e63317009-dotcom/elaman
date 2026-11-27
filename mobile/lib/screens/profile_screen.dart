import 'package:flutter/material.dart';

/// SmartTrip Ethiopia — Professional user profile screen.
///
/// Backend integration is injected through callbacks so this screen does not
/// assume API endpoints that may not exist in your FastAPI backend.
class ProfileScreen extends StatefulWidget {
  const ProfileScreen({
    super.key,
    this.initialProfile,
    this.onSaveProfile,
    this.onSignOut,
    this.onChangePassword,
    this.onManagePrivacy,
  });

  final SmartTripProfile? initialProfile;

  /// Connect this callback to your FastAPI profile-update service.
  final Future<void> Function(SmartTripProfile profile)? onSaveProfile;

  /// Connect this callback to your authentication/session service.
  final Future<void> Function()? onSignOut;

  final VoidCallback? onChangePassword;
  final VoidCallback? onManagePrivacy;

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

/// Profile data used by this screen.
///
/// Map these fields to your existing backend user model when integrating.
class SmartTripProfile {
  const SmartTripProfile({
    required this.fullName,
    required this.email,
    this.phone = '',
    this.city = '',
    this.bio = '',
    this.avatarUrl,
    this.membership = 'Traveler',
    this.completedTrips = 0,
    this.savedPlaces = 0,
    this.loyaltyPoints = 0,
  });

  final String fullName;
  final String email;
  final String phone;
  final String city;
  final String bio;
  final String? avatarUrl;
  final String membership;
  final int completedTrips;
  final int savedPlaces;
  final int loyaltyPoints;

  SmartTripProfile copyWith({
    String? fullName,
    String? email,
    String? phone,
    String? city,
    String? bio,
  }) {
    return SmartTripProfile(
      fullName: fullName ?? this.fullName,
      email: email ?? this.email,
      phone: phone ?? this.phone,
      city: city ?? this.city,
      bio: bio ?? this.bio,
      avatarUrl: avatarUrl,
      membership: membership,
      completedTrips: completedTrips,
      savedPlaces: savedPlaces,
      loyaltyPoints: loyaltyPoints,
    );
  }
}

class _ProfileScreenState extends State<ProfileScreen> {
  static const Color _green = Color(0xFF1B5E20);
  static const Color _darkGreen = Color(0xFF123D18);
  static const Color _amber = Color(0xFFFF8F00);
  static const Color _pageBackground = Color(0xFFF6F8F5);

  late SmartTripProfile _profile;

  bool _isEditing = false;
  bool _isSaving = false;
  bool _isSigningOut = false;
  bool _tripNotifications = true;
  bool _bookingNotifications = true;
  bool _promotionalNotifications = false;

  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();

  late final TextEditingController _nameController;
  late final TextEditingController _emailController;
  late final TextEditingController _phoneController;
  late final TextEditingController _cityController;
  late final TextEditingController _bioController;

  @override
  void initState() {
    super.initState();

    _profile =
        widget.initialProfile ??
        const SmartTripProfile(
          fullName: 'SmartTrip Traveler',
          email: '',
          membership: 'Explorer',
        );

    _nameController = TextEditingController(text: _profile.fullName);
    _emailController = TextEditingController(text: _profile.email);
    _phoneController = TextEditingController(text: _profile.phone);
    _cityController = TextEditingController(text: _profile.city);
    _bioController = TextEditingController(text: _profile.bio);
  }

  @override
  void didUpdateWidget(covariant ProfileScreen oldWidget) {
    super.didUpdateWidget(oldWidget);

    if (oldWidget.initialProfile != widget.initialProfile &&
        widget.initialProfile != null &&
        !_isEditing) {
      _profile = widget.initialProfile!;
      _syncControllers();
    }
  }

  void _syncControllers() {
    _nameController.text = _profile.fullName;
    _emailController.text = _profile.email;
    _phoneController.text = _profile.phone;
    _cityController.text = _profile.city;
    _bioController.text = _profile.bio;
  }

  @override
  void dispose() {
    _nameController.dispose();
    _emailController.dispose();
    _phoneController.dispose();
    _cityController.dispose();
    _bioController.dispose();
    super.dispose();
  }

  void _showMessage(String message, {bool isError = false}) {
    if (!mounted) return;

    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(message),
          behavior: SnackBarBehavior.floating,
          backgroundColor: isError ? Colors.red.shade700 : _darkGreen,
        ),
      );
  }

  String get _initials {
    final parts = _profile.fullName
        .trim()
        .split(RegExp(r'\s+'))
        .where((part) => part.isNotEmpty)
        .toList();

    if (parts.isEmpty) return 'ST';
    if (parts.length == 1) {
      return parts.first
          .substring(0, parts.first.length >= 2 ? 2 : 1)
          .toUpperCase();
    }

    return '${parts.first[0]}${parts.last[0]}'.toUpperCase();
  }

  Future<void> _saveProfile() async {
    if (!_formKey.currentState!.validate()) return;

    final updatedProfile = _profile.copyWith(
      fullName: _nameController.text.trim(),
      email: _emailController.text.trim(),
      phone: _phoneController.text.trim(),
      city: _cityController.text.trim(),
      bio: _bioController.text.trim(),
    );

    if (widget.onSaveProfile == null) {
      _showMessage(
        'Profile saving is not connected yet. Connect your FastAPI '
        'profile-update service before saving changes.',
        isError: true,
      );
      return;
    }

    setState(() => _isSaving = true);

    try {
      await widget.onSaveProfile!(updatedProfile);

      if (!mounted) return;

      setState(() {
        _profile = updatedProfile;
        _isEditing = false;
      });

      _showMessage('Profile updated successfully.');
    } catch (error) {
      if (!mounted) return;
      _showMessage(
        'Could not update your profile. Please try again.',
        isError: true,
      );
    } finally {
      if (mounted) {
        setState(() => _isSaving = false);
      }
    }
  }

  void _cancelEditing() {
    _syncControllers();
    setState(() => _isEditing = false);
  }

  Future<void> _confirmSignOut() async {
    if (_isSigningOut) return;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        icon: const Icon(Icons.logout_rounded, color: Colors.red),
        title: const Text('Sign out?'),
        content: const Text(
          'Are you sure you want to sign out of SmartTrip Ethiopia?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.red.shade700),
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Sign out'),
          ),
        ],
      ),
    );

    if (confirmed != true || !mounted) return;

    if (widget.onSignOut == null) {
      _showMessage(
        'Sign-out is not connected to your authentication service.',
        isError: true,
      );
      return;
    }

    setState(() => _isSigningOut = true);

    try {
      await widget.onSignOut!();

      // Navigation to the login screen should be handled by the app's
      // authentication state/router after the session has been cleared.
    } catch (_) {
      if (mounted) {
        _showMessage('Unable to sign out. Please try again.', isError: true);
      }
    } finally {
      if (mounted) {
        setState(() => _isSigningOut = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _pageBackground,
      body: SafeArea(
        child: CustomScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            SliverToBoxAdapter(child: _buildTopBar()),
            SliverToBoxAdapter(child: _buildProfileHeader()),
            SliverToBoxAdapter(child: _buildStatistics()),
            SliverToBoxAdapter(child: _buildPersonalInformation()),
            SliverToBoxAdapter(child: _buildPreferences()),
            SliverToBoxAdapter(child: _buildAccountSecurity()),
            SliverToBoxAdapter(child: _buildSignOutButton()),
            const SliverToBoxAdapter(child: SizedBox(height: 32)),
          ],
        ),
      ),
    );
  }

  Widget _buildTopBar() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 18, 20, 16),
      child: Row(
        children: [
          Container(
            height: 44,
            width: 44,
            decoration: BoxDecoration(
              color: _green,
              borderRadius: BorderRadius.circular(14),
            ),
            child: const Icon(
              Icons.explore_rounded,
              color: Colors.white,
              size: 27,
            ),
          ),
          const SizedBox(width: 12),
          const Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'SmartTrip',
                  style: TextStyle(
                    fontSize: 21,
                    fontWeight: FontWeight.w800,
                    color: _darkGreen,
                    letterSpacing: -0.5,
                  ),
                ),
                Text(
                  'ETHIOPIA  •  YOUR JOURNEY',
                  style: TextStyle(
                    fontSize: 9,
                    letterSpacing: 1.2,
                    fontWeight: FontWeight.w700,
                    color: Colors.black54,
                  ),
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: 'Profile options',
            onPressed: () =>
                _showMessage('Profile options are available below.'),
            icon: const Icon(Icons.more_horiz_rounded),
          ),
        ],
      ),
    );
  }

  Widget _buildProfileHeader() {
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 16),
      padding: const EdgeInsets.fromLTRB(22, 24, 22, 22),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [_darkGreen, _green],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(26),
        boxShadow: [
          BoxShadow(
            color: _green.withValues(alpha: 0.17),
            blurRadius: 22,
            offset: const Offset(0, 9),
          ),
        ],
      ),
      child: Column(
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Stack(
                clipBehavior: Clip.none,
                children: [
                  Container(
                    padding: const EdgeInsets.all(4),
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: Colors.white.withValues(alpha: 0.65),
                        width: 2,
                      ),
                    ),
                    child: _buildAvatar(radius: 42),
                  ),
                  Positioned(
                    bottom: 0,
                    right: 0,
                    child: Container(
                      height: 28,
                      width: 28,
                      decoration: BoxDecoration(
                        color: _amber,
                        shape: BoxShape.circle,
                        border: Border.all(color: _green, width: 2),
                      ),
                      child: const Icon(
                        Icons.edit_rounded,
                        color: Colors.white,
                        size: 14,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.only(top: 7),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _profile.fullName,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 21,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 5),
                      Text(
                        _profile.email.isEmpty
                            ? 'Email not provided'
                            : _profile.email,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: Colors.white.withValues(alpha: 0.8),
                          fontSize: 12,
                        ),
                      ),
                      const SizedBox(height: 10),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 5,
                        ),
                        decoration: BoxDecoration(
                          color: _amber.withValues(alpha: 0.18),
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(
                            color: _amber.withValues(alpha: 0.65),
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(
                              Icons.workspace_premium_rounded,
                              size: 14,
                              color: Color(0xFFFFD180),
                            ),
                            const SizedBox(width: 5),
                            Flexible(
                              child: Text(
                                _profile.membership,
                                style: const TextStyle(
                                  color: Color(0xFFFFD180),
                                  fontWeight: FontWeight.w700,
                                  fontSize: 11,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 22),
          Container(height: 1, color: Colors.white.withValues(alpha: 0.17)),
          const SizedBox(height: 17),
          Row(
            children: [
              const Icon(
                Icons.location_on_outlined,
                color: Color(0xFFFFD180),
                size: 18,
              ),
              const SizedBox(width: 7),
              Expanded(
                child: Text(
                  _profile.city.isEmpty ? 'Add your city' : _profile.city,
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.92),
                    fontSize: 13,
                  ),
                ),
              ),
              TextButton(
                onPressed: () {
                  _syncControllers();
                  setState(() => _isEditing = true);
                },
                style: TextButton.styleFrom(
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                ),
                child: const Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.edit_outlined, size: 15),
                    SizedBox(width: 5),
                    Text('Edit profile'),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildAvatar({required double radius}) {
    final avatarUrl = _profile.avatarUrl;

    if (avatarUrl != null && avatarUrl.trim().isNotEmpty) {
      return CircleAvatar(
        radius: radius,
        backgroundColor: Colors.white,
        backgroundImage: NetworkImage(avatarUrl),
        onBackgroundImageError: (exception, stackTrace) {},
        child: null,
      );
    }

    return CircleAvatar(
      radius: radius,
      backgroundColor: const Color(0xFFE0EBDD),
      child: Text(
        _initials,
        style: TextStyle(
          color: _green,
          fontSize: radius * 0.65,
          fontWeight: FontWeight.w800,
        ),
      ),
    );
  }

  Widget _buildStatistics() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 22, 16, 8),
      child: Row(
        children: [
          Expanded(
            child: _StatCard(
              icon: Icons.directions_bus_rounded,
              value: '${_profile.completedTrips}',
              label: 'Trips',
              iconColor: _green,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: _StatCard(
              icon: Icons.bookmark_rounded,
              value: '${_profile.savedPlaces}',
              label: 'Saved places',
              iconColor: const Color(0xFF1976D2),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: _StatCard(
              icon: Icons.stars_rounded,
              value: '${_profile.loyaltyPoints}',
              label: 'Points',
              iconColor: _amber,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPersonalInformation() {
    return _sectionCard(
      title: 'Personal information',
      subtitle: 'Your profile details',
      icon: Icons.person_outline_rounded,
      trailing: _isEditing
          ? null
          : IconButton(
              tooltip: 'Edit personal information',
              onPressed: () {
                _syncControllers();
                setState(() => _isEditing = true);
              },
              icon: const Icon(Icons.edit_outlined, color: _green),
            ),
      child: _isEditing ? _buildEditForm() : _buildInformationList(),
    );
  }

  Widget _buildInformationList() {
    return Column(
      children: [
        _InfoRow(
          icon: Icons.person_outline_rounded,
          label: 'Full name',
          value: _profile.fullName,
        ),
        _InfoRow(
          icon: Icons.email_outlined,
          label: 'Email address',
          value: _profile.email.isEmpty ? 'Not provided' : _profile.email,
        ),
        _InfoRow(
          icon: Icons.phone_outlined,
          label: 'Phone number',
          value: _profile.phone.isEmpty ? 'Not provided' : _profile.phone,
        ),
        _InfoRow(
          icon: Icons.location_city_outlined,
          label: 'City',
          value: _profile.city.isEmpty ? 'Not provided' : _profile.city,
          showDivider: false,
        ),
        if (_profile.bio.trim().isNotEmpty)
          _InfoRow(
            icon: Icons.notes_rounded,
            label: 'About me',
            value: _profile.bio,
            showDivider: false,
          ),
      ],
    );
  }

  Widget _buildEditForm() {
    return Form(
      key: _formKey,
      child: Column(
        children: [
          _buildTextField(
            controller: _nameController,
            label: 'Full name',
            icon: Icons.person_outline_rounded,
            validator: (value) {
              if (value == null || value.trim().length < 2) {
                return 'Enter your full name.';
              }
              return null;
            },
          ),
          const SizedBox(height: 14),
          _buildTextField(
            controller: _emailController,
            label: 'Email address',
            icon: Icons.email_outlined,
            keyboardType: TextInputType.emailAddress,
            validator: (value) {
              final email = value?.trim() ?? '';
              if (email.isNotEmpty &&
                  !RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(email)) {
                return 'Enter a valid email address.';
              }
              return null;
            },
          ),
          const SizedBox(height: 14),
          _buildTextField(
            controller: _phoneController,
            label: 'Phone number',
            icon: Icons.phone_outlined,
            keyboardType: TextInputType.phone,
          ),
          const SizedBox(height: 14),
          _buildTextField(
            controller: _cityController,
            label: 'City',
            icon: Icons.location_city_outlined,
          ),
          const SizedBox(height: 14),
          _buildTextField(
            controller: _bioController,
            label: 'About me',
            icon: Icons.notes_rounded,
            maxLines: 3,
            maxLength: 180,
          ),
          const SizedBox(height: 18),
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: _isSaving ? null : _cancelEditing,
                  child: const Text('Cancel'),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: FilledButton.icon(
                  onPressed: _isSaving ? null : _saveProfile,
                  style: FilledButton.styleFrom(
                    backgroundColor: _green,
                    foregroundColor: Colors.white,
                  ),
                  icon: _isSaving
                      ? const SizedBox(
                          height: 17,
                          width: 17,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : const Icon(Icons.save_outlined, size: 18),
                  label: Text(_isSaving ? 'Saving...' : 'Save changes'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildTextField({
    required TextEditingController controller,
    required String label,
    required IconData icon,
    TextInputType? keyboardType,
    String? Function(String?)? validator,
    int maxLines = 1,
    int? maxLength,
  }) {
    return TextFormField(
      controller: controller,
      keyboardType: keyboardType,
      validator: validator,
      maxLines: maxLines,
      maxLength: maxLength,
      textCapitalization: TextCapitalization.sentences,
      decoration: InputDecoration(
        labelText: label,
        prefixIcon: Icon(icon, size: 20),
        filled: true,
        fillColor: _pageBackground,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide.none,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: Colors.grey.shade200),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: _green, width: 1.5),
        ),
      ),
    );
  }

  Widget _buildPreferences() {
    return _sectionCard(
      title: 'Preferences',
      subtitle: 'Personalize your SmartTrip experience',
      icon: Icons.tune_rounded,
      child: Column(
        children: [
          _PreferenceTile(
            icon: Icons.route_rounded,
            title: 'Trip updates',
            subtitle: 'Departure and route notifications',
            value: _tripNotifications,
            onChanged: (value) {
              setState(() => _tripNotifications = value);
              _showMessage(
                'Trip notification preference changed in this session.',
              );
            },
          ),
          _PreferenceTile(
            icon: Icons.confirmation_number_outlined,
            title: 'Booking alerts',
            subtitle: 'Booking and ticket status updates',
            value: _bookingNotifications,
            onChanged: (value) {
              setState(() => _bookingNotifications = value);
              _showMessage('Booking alert preference changed in this session.');
            },
          ),
          _PreferenceTile(
            icon: Icons.campaign_outlined,
            title: 'Offers and promotions',
            subtitle: 'Travel deals and special offers',
            value: _promotionalNotifications,
            onChanged: (value) {
              setState(() => _promotionalNotifications = value);
              _showMessage('Promotion preference changed in this session.');
            },
            showDivider: false,
          ),
        ],
      ),
    );
  }

  Widget _buildAccountSecurity() {
    return _sectionCard(
      title: 'Account and security',
      subtitle: 'Protect your account',
      icon: Icons.shield_outlined,
      child: Column(
        children: [
          _ActionTile(
            icon: Icons.lock_outline_rounded,
            title: 'Change password',
            subtitle: 'Update your account password securely',
            onTap:
                widget.onChangePassword ??
                () => _showMessage(
                  'Connect your password-change screen or API.',
                  isError: true,
                ),
          ),
          _ActionTile(
            icon: Icons.privacy_tip_outlined,
            title: 'Privacy and permissions',
            subtitle: 'Manage your privacy settings',
            onTap:
                widget.onManagePrivacy ??
                () => _showMessage(
                  'Connect your privacy settings screen.',
                  isError: true,
                ),
          ),
          _ActionTile(
            icon: Icons.help_outline_rounded,
            title: 'Help and support',
            subtitle: 'Get assistance with your journey',
            onTap: () =>
                _showMessage('Connect your SmartTrip help and support screen.'),
          ),
          _ActionTile(
            icon: Icons.info_outline_rounded,
            title: 'About SmartTrip',
            subtitle: 'Version and application information',
            showDivider: false,
            onTap: () => showAboutDialog(
              context: context,
              applicationName: 'SmartTrip Ethiopia',
              applicationVersion: '1.0.0',
              applicationIcon: const Icon(
                Icons.explore_rounded,
                color: _green,
                size: 36,
              ),
              children: const [
                Text(
                  'SmartTrip Ethiopia helps travelers explore '
                  'transportation and travel services.',
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSignOutButton() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      child: OutlinedButton.icon(
        onPressed: _isSigningOut ? null : _confirmSignOut,
        style: OutlinedButton.styleFrom(
          foregroundColor: Colors.red.shade700,
          minimumSize: const Size.fromHeight(54),
          side: BorderSide(color: Colors.red.shade100),
          backgroundColor: Colors.white,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
        ),
        icon: _isSigningOut
            ? const SizedBox(
                height: 18,
                width: 18,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            : const Icon(Icons.logout_rounded),
        label: Text(
          _isSigningOut ? 'Signing out...' : 'Sign out',
          style: const TextStyle(fontWeight: FontWeight.w700),
        ),
      ),
    );
  }

  Widget _sectionCard({
    required String title,
    required String subtitle,
    required IconData icon,
    required Widget child,
    Widget? trailing,
  }) {
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 14, 16, 0),
      padding: const EdgeInsets.fromLTRB(17, 17, 17, 10),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: const Color(0xFFE9EEE7)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.025),
            blurRadius: 14,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        children: [
          Row(
            children: [
              Container(
                height: 42,
                width: 42,
                decoration: BoxDecoration(
                  color: const Color(0xFFEAF3E8),
                  borderRadius: BorderRadius.circular(13),
                ),
                child: Icon(icon, color: _green, size: 22),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: const TextStyle(
                        color: Color(0xFF202820),
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      subtitle,
                      style: TextStyle(
                        color: Colors.grey.shade600,
                        fontSize: 11,
                      ),
                    ),
                  ],
                ),
              ),
              ?trailing,
            ],
          ),
          const SizedBox(height: 14),
          child,
        ],
      ),
    );
  }
}

class _StatCard extends StatelessWidget {
  const _StatCard({
    required this.icon,
    required this.value,
    required this.label,
    required this.iconColor,
  });

  final IconData icon;
  final String value;
  final String label;
  final Color iconColor;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 6),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(19),
        border: Border.all(color: const Color(0xFFE9EEE7)),
      ),
      child: Column(
        children: [
          Icon(icon, color: iconColor, size: 23),
          const SizedBox(height: 8),
          Text(
            value,
            style: const TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.w800,
              color: Color(0xFF202820),
            ),
          ),
          const SizedBox(height: 3),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 10,
              color: Colors.grey.shade600,
              fontWeight: FontWeight.w500,
            ),
          ),
        ],
      ),
    );
  }
}

class _InfoRow extends StatelessWidget {
  const _InfoRow({
    required this.icon,
    required this.label,
    required this.value,
    this.showDivider = true,
  });

  final IconData icon;
  final String label;
  final String value;
  final bool showDivider;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(icon, size: 20, color: const Color(0xFF718071)),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      label,
                      style: TextStyle(
                        fontSize: 11,
                        color: Colors.grey.shade600,
                      ),
                    ),
                    const SizedBox(height: 4),
                    SelectableText(
                      value,
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: Color(0xFF273027),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        if (showDivider) Divider(height: 1, color: Colors.grey.shade100),
      ],
    );
  }
}

class _PreferenceTile extends StatelessWidget {
  const _PreferenceTile({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.value,
    required this.onChanged,
    this.showDivider = true,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;
  final bool showDivider;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Row(
            children: [
              Icon(icon, color: const Color(0xFF718071), size: 21),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      subtitle,
                      style: TextStyle(
                        color: Colors.grey.shade600,
                        fontSize: 10,
                      ),
                    ),
                  ],
                ),
              ),
              Switch.adaptive(
                value: value,
                activeTrackColor: const Color(0xFF1B5E20),
                onChanged: onChanged,
              ),
            ],
          ),
        ),
        if (showDivider) Divider(height: 1, color: Colors.grey.shade100),
      ],
    );
  }
}

class _ActionTile extends StatelessWidget {
  const _ActionTile({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.showDivider = true,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;
  final bool showDivider;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        ListTile(
          contentPadding: const EdgeInsets.symmetric(vertical: 2),
          leading: Container(
            height: 40,
            width: 40,
            decoration: BoxDecoration(
              color: const Color(0xFFF1F4EF),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(icon, color: const Color(0xFF526652), size: 21),
          ),
          title: Text(
            title,
            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
          ),
          subtitle: Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              subtitle,
              style: TextStyle(color: Colors.grey.shade600, fontSize: 10),
            ),
          ),
          trailing: const Icon(
            Icons.chevron_right_rounded,
            color: Color(0xFF829082),
          ),
          onTap: onTap,
        ),
        if (showDivider) Divider(height: 1, color: Colors.grey.shade100),
      ],
    );
  }
}
