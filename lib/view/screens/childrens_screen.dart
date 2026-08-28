import 'dart:async';

import 'package:flutter/material.dart';
import 'package:get_it/get_it.dart';
import 'package:kids_space/controller/auth_controller.dart';
import 'package:kids_space/controller/collaborator_controller.dart';
import 'package:kids_space/controller/company_controller.dart';
import 'package:kids_space/controller/child_controller.dart';
import 'package:kids_space/controller/parent_controller.dart';
import 'package:kids_space/controller/attendance_controller.dart';
import 'package:kids_space/model/parent.dart';
import 'package:kids_space/model/child.dart';
import 'package:kids_space/model/user_type.dart';
import 'package:kids_space/util/localization_service.dart';
import 'package:kids_space/util/string_utils.dart';
import 'package:kids_space/view/screens/profile_screen.dart';
import 'package:kids_space/view/widgets/edit_entity_bottom_sheet.dart';
import 'package:kids_space/view/widgets/skeleton_list.dart';
import 'package:kids_space/view/widgets/child_consent_dialog.dart';

class ChildrensScreen extends StatefulWidget {
  final bool onlyActive;
  const ChildrensScreen({super.key, this.onlyActive = false});

  @override
  State<ChildrensScreen> createState() => _ChildrensScreenState();
}

class _ChildrensScreenState extends State<ChildrensScreen> {
  final AuthController _authController = GetIt.I.get<AuthController>();
  final CollaboratorController _collaboratorController =
      GetIt.I.get<CollaboratorController>();
  final CompanyController _companyController = GetIt.I.get<CompanyController>();
  final ChildController _childController = GetIt.I.get<ChildController>();
  final ParentController _parentController = GetIt.I.get<ParentController>();
  final AttendanceController _attendanceController =
      GetIt.I.get<AttendanceController>();

  bool get _canManageChildren {
    final role = _authController.role.toString().toLowerCase();
    final userType = _collaboratorController.loggedCollaborator?.userType;
    return role.contains('company') ||
        role.contains('collaborator') ||
        userType == UserType.company ||
        userType == UserType.collaborator;
  }

  final TextEditingController _searchController = TextEditingController();
  Timer? _debounce;
  bool _pendingAttendanceSync = false;
  bool _isLoadingActive = false;
  List<Child> _allChildren = [];
  List<Child> _filteredChildren = [];
  Map<String, List<Parent>> _childrenResponsibles = {};

  @override
  void initState() {
    super.initState();
    _searchController.addListener(_onSearchChanged);
    if (widget.onlyActive) {
      _attendanceController.addListener(_attendanceListener);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _loadActiveChildrenWithResponsibles();
      });
    } else {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _onRefresh();
      });
    }
  }

  @override
  void dispose() {
    _attendanceController.removeListener(_attendanceListener);
    _debounce?.cancel();
    _searchController.removeListener(_onSearchChanged);
    _searchController.dispose();
    super.dispose();
  }

  void _attendanceListener() {
    if (!mounted || !widget.onlyActive || _pendingAttendanceSync) return;
    _pendingAttendanceSync = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _pendingAttendanceSync = false;
      if (!mounted || !widget.onlyActive) return;

      // Recompute active children from existing controller state when
      // attendance data changes. Deferring avoids setState during build.
      final companyId = _companyController.company?.id;
      final actives = _childController.activeCheckedInChildren(companyId);
      actives.sort((a, b) => (a.name ?? '').compareTo(b.name ?? ''));
      final respMap = _childController.getChildrenWithResponsibles(actives);

      setState(() {
        _allChildren = actives;
        _filteredChildren = List.from(_allChildren);
        _childrenResponsibles = respMap;
      });
    });
  }

  void _onSearchChanged() {
    if (_debounce?.isActive ?? false) _debounce!.cancel();
    _debounce = Timer(const Duration(milliseconds: 300), () {
      final query = _searchController.text.trim();
      if (widget.onlyActive) {
        final q = query.toLowerCase();
        setState(() {
          _filteredChildren = _allChildren.where((child) {
            final name = child.name?.toLowerCase() ?? '';
            final responsibles = _childrenResponsibles[child.id] ?? [];
            final responsibleName = responsibles.isNotEmpty
                ? responsibles.first.name?.toLowerCase() ?? ''
                : '';
            return name.contains(q) || responsibleName.contains(q);
          }).toList();
        });
      } else {
        _childController.childFilter = query;
        if (mounted) setState(() {});
      }
    });
  }

  Future<void> _onRefresh() async {
    final companyId = _companyController.company?.id;
    await _childController.refreshChildrenForCompany(companyId);
  }

  Future<void> _loadActiveChildrenWithResponsibles() async {
    if (mounted) {
      setState(() {
        _isLoadingActive = true;
      });
    }
    final companyId = _companyController.company?.id;
    if (companyId == null) {
      if (mounted) {
        setState(() {
          _allChildren = [];
          _filteredChildren = [];
          _childrenResponsibles = {};
          _isLoadingActive = false;
        });
      }
      return;
    }
    // ensure children cache is fresh
    await _childController.refreshChildrenForCompany(companyId);
    // ensure attendance active list is loaded from API
    try {
      await _attendanceController.loadActiveCheckinsForCompany(companyId);
    } catch (_) {}

    final actives = _childController.activeCheckedInChildren(companyId);
    actives.sort((a, b) => (a.name ?? '').compareTo(b.name ?? ''));
    final respMap = _childController.getChildrenWithResponsibles(actives);

    if (mounted) {
      setState(() {
        _allChildren = actives;
        _filteredChildren = List.from(_allChildren);
        _childrenResponsibles = respMap;
        _isLoadingActive = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final bool showAppBar = Navigator.canPop(context);
    final double topSpacing = showAppBar
        ? 8.0
        : 8 + MediaQuery.of(context).padding.top;

    return Scaffold(
      appBar: showAppBar
          ? AppBar(
              title: Text(widget.onlyActive ? 'Crianças ativas' : 'Crianças'),
              leading: Navigator.canPop(context) ? const BackButton() : null,
            )
          : null,
      floatingActionButton: (!widget.onlyActive && _canManageChildren)
          ? FloatingActionButton(
              onPressed: _onAddChild,
              tooltip: translate('profile.edit_child'),
              child: const Icon(Icons.add),
            )
          : null,
      body: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Expanded(
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: 720),
              child: Padding(
                padding: const EdgeInsets.all(16.0),
                child: Column(
                  children: [
                    SizedBox(height: topSpacing),
                    _searchField(),
                    const SizedBox(height: 16),
                    _childrenList(),
                    const SizedBox(height: 16),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _searchField() {
    return TextField(
      controller: _searchController,
      decoration: InputDecoration(
        labelText: 'Buscar criança',
        prefixIcon: const Icon(Icons.search),
        border: const OutlineInputBorder(),
        suffixIcon: _searchController.text.isEmpty
            ? null
            : IconButton(
                icon: const Icon(Icons.clear),
                onPressed: () {
                  _searchController.clear();
                  setState(() {
                    _childController.childFilter = '';
                  });
                },
              ),
      ),
    );
  }

  Widget _childrenList() {
    if (widget.onlyActive) {
      return Expanded(
        child: RefreshIndicator(
          onRefresh: () async => await _loadActiveChildrenWithResponsibles(),
          child: Builder(
            builder: (_) {
              if (_isLoadingActive) {
                return const SkeletonList(itemCount: 6);
              }

              if (_allChildren.isEmpty) {
                return ListView(
                  padding: const EdgeInsets.only(
                    top: 8.0,
                    left: 8.0,
                    right: 8.0,
                  ),
                  children: [
                    Center(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 24.0),
                        child: Text(
                          _searchController.text.isEmpty
                              ? 'Nenhuma criança ativa'
                              : 'Nenhuma criança encontrada',
                          style: const TextStyle(
                            color: Colors.grey,
                            fontSize: 16,
                          ),
                        ),
                      ),
                    ),
                  ],
                );
              }

              return ListView.builder(
                padding: const EdgeInsets.only(top: 8.0, left: 8.0, right: 8.0),
                itemCount: _filteredChildren.length,
                itemBuilder: (context, index) =>
                    _childTile(_filteredChildren[index]),
              );
            },
          ),
        ),
      );
    }

    return Expanded(
      child: RefreshIndicator(
        onRefresh: () async => await _onRefresh(),
        child: AnimatedBuilder(
          animation: _childController,
          builder: (_, __) {
            final filtered = _childController.filteredChildren;

            if (_childController.refreshLoading) {
              return _buildSkeletonList();
            }

            if (filtered.isEmpty) {
              return ListView(
                padding: const EdgeInsets.only(top: 8.0, left: 8.0, right: 8.0),
                children: [
                  Center(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 24.0),
                      child: Text(
                        _searchController.text.isEmpty
                            ? 'Nenhuma criança cadastrada'
                            : 'Nenhuma criança encontrada',
                        style: const TextStyle(
                          color: Colors.grey,
                          fontSize: 16,
                        ),
                      ),
                    ),
                  ),
                ],
              );
            }
            final sorted = List<Child>.from(filtered)
              ..sort((a, b) {
                final aActive = (a.checkedIn ?? false) ? 0 : 1;
                final bActive = (b.checkedIn ?? false) ? 0 : 1;
                return aActive.compareTo(bActive);
              });
            return ListView.builder(
              padding: const EdgeInsets.only(top: 8.0, left: 8.0, right: 8.0),
              itemCount: sorted.length,
              itemBuilder: (context, index) => _childTile(sorted[index]),
            );
          },
        ),
      ),
    );
  }

  Future<void> _onAddChild() async {
    final companyId = _companyController.company?.id;

    final personalFields = [
      FieldDefinition(
        key: 'name',
        label: translate('profile.name'),
        initialValue: null,
        required: true,
      ),
      FieldDefinition(
        key: 'email',
        label: translate('profile.email'),
        type: FieldType.email,
        initialValue: null,
      ),
      FieldDefinition(
        key: 'birthDate',
        label: translate('profile.birth_date'),
        type: FieldType.date,
        initialValue: null,
      ),
      FieldDefinition(
        key: 'phone',
        label: translate('profile.phone'),
        type: FieldType.phone,
        initialValue: null,
      ),
      FieldDefinition(
        key: 'document',
        label: translate('profile.document'),
        initialValue: null,
      ),
    ];

    final personalRes = await showEditEntityBottomSheet(
      context: context,
      title: translate('children.add_title'),
      fields: personalFields,
    );
    if (personalRes == null || !mounted) return;

    final inherit = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(translate('profile.address_title')),
        content: Text(translate('ui.inherit_address_question')),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(translate('ui.no')),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(translate('ui.yes')),
          ),
        ],
      ),
    );
    if (inherit == null || !mounted) return;

    Map<String, dynamic>? addressRes;
    if (inherit == false) {
      final addressFields = [
        FieldDefinition(
          key: 'address',
          label: translate('profile.address'),
          initialValue: null,
        ),
        FieldDefinition(
          key: 'addressNumber',
          label: translate('profile.address_number'),
          initialValue: null,
        ),
        FieldDefinition(
          key: 'addressComplement',
          label: translate('profile.address_complement'),
          initialValue: null,
        ),
        FieldDefinition(
          key: 'neighborhood',
          label: translate('profile.neighborhood'),
          initialValue: null,
        ),
        FieldDefinition(
          key: 'city',
          label: translate('profile.city'),
          initialValue: null,
        ),
        FieldDefinition(
          key: 'state',
          label: translate('profile.state'),
          initialValue: null,
        ),
        FieldDefinition(
          key: 'zipCode',
          label: translate('profile.zip_code'),
          initialValue: null,
        ),
      ];
      addressRes = await showEditEntityBottomSheet(
        context: context,
        title: translate('profile.edit_address'),
        fields: addressFields,
      );
      if (addressRes == null || !mounted) return;
    }

    final consentRes = await showChildConsentDialog(context);
    if (consentRes == null || !consentRes.accepted || !mounted) return;

    final payload = <String, dynamic>{
      'name': personalRes['name']?.toString(),
      'email': personalRes['email']?.toString(),
      'document': personalRes['document']?.toString(),
      'contact': personalRes['phone']?.toString(),
      'birthDate': personalRes['birthDate']?.toString(),
      'companyId': companyId,
      'parents': [],
      'consent': {
        'accepted': consentRes.accepted,
        'acceptedByName': consentRes.acceptedByName,
        'termsVersion': '1.0',
      },
    };

    if (inherit == false && addressRes != null) {
      payload['address'] = {
        'street': addressRes['address']?.toString(),
        'number': addressRes['addressNumber']?.toString(),
        'complement': addressRes['addressComplement']?.toString(),
        'neighborhood': addressRes['neighborhood']?.toString(),
        'city': addressRes['city']?.toString(),
        'state': addressRes['state']?.toString(),
        'zipcode': addressRes['zipCode']?.toString(),
      };
    }

    bool success = false;
    try {
      final created = await _childController.createChild(payload);
      success = created.id != null;
    } catch (_) {
      success = false;
    }

    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(
          success ? translate('common.success') : translate('common.error'),
        ),
        content: Text(
          success
              ? translate('children.created')
              : translate('children.create_error'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text(translate('buttons.ok')),
          ),
        ],
      ),
    );
  }

  Widget _buildSkeletonList() {
    return const SkeletonList(itemCount: 8);
  }

  Widget _childTile(Child child) {
    final firstResponsible = child.parents != null && child.parents!.isNotEmpty
        ? _parentController.getUserById(child.parents!.first)
        : null;
    final isCheckedIn = child.checkedIn ?? false;
    final hasHealth = child.healthInfo != null && !child.healthInfo!.isEmpty;

    return Padding(
      key: ValueKey(child.id),
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute(builder: (_) => ProfileScreen(selectedChild: child)),
          ),
          borderRadius: BorderRadius.circular(12),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: const Color(0xFFEEF1F7)),
            ),
            child: Row(
              children: [
                Stack(
                  children: [
                    CircleAvatar(
                      radius: 22,
                      backgroundColor:
                          Theme.of(context).colorScheme.primaryContainer,
                      child: Text(
                        getInitials(child.name),
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          color: Theme.of(context).colorScheme.primary,
                        ),
                      ),
                    ),
                    if (isCheckedIn)
                      Positioned(
                        right: 0,
                        bottom: 0,
                        child: Container(
                          width: 12,
                          height: 12,
                          decoration: BoxDecoration(
                            color: const Color(0xFF388E3C),
                            shape: BoxShape.circle,
                            border: Border.all(color: Colors.white, width: 2),
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              child.name ?? '—',
                              style: const TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w600,
                                color: Color(0xFF0F1218),
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          if (isCheckedIn)
                            Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 7, vertical: 3),
                              decoration: BoxDecoration(
                                color: const Color(0xFF388E3C),
                                borderRadius: BorderRadius.circular(20),
                              ),
                              child: const Text(
                                'Presente',
                                style: TextStyle(
                                  fontSize: 10,
                                  fontWeight: FontWeight.w700,
                                  color: Colors.white,
                                ),
                              ),
                            ),
                          if (hasHealth) ...[
                            const SizedBox(width: 4),
                            const Icon(Icons.health_and_safety_rounded,
                                size: 16, color: Color(0xFFE65100)),
                          ],
                        ],
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'Resp.: ${firstResponsible?.name ?? '—'}',
                        style: const TextStyle(
                            fontSize: 12, color: Color(0xFF9AA3B5)),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
                const Icon(Icons.chevron_right_rounded,
                    size: 18, color: Color(0xFFC4CADA)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
