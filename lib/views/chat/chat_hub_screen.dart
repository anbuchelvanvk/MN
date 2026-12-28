import 'daily_reports_screen.dart';
import '../../core/widgets/mn_app_bar.dart';
import '../../core/widgets/person_avatar.dart';
import '../../core/widgets/pillar_kit.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../../core/theme/app_colors.dart';
import '../../models/employee_model.dart';
import '../../models/chat_message_model.dart';
import '../../providers/ecosystem_provider.dart';
import 'chat_conversation_screen.dart';
import 'chat_group_screens.dart';
import '../../models/chat_group_model.dart';
import '../../core/widgets/employee_avatar.dart';

class ChatHubScreen extends StatefulWidget {
  /// Called by the back button when the hub is the first page of a floating chat window.
  final VoidCallback? onClose;

  const ChatHubScreen({super.key, this.onClose});

  @override
  State<ChatHubScreen> createState() => _ChatHubScreenState();
}

class _ChatHubScreenState extends State<ChatHubScreen> with SingleTickerProviderStateMixin {
  late TabController _tabController;
  final TextEditingController _searchController = TextEditingController();
  String _searchQuery = '';

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
  }

  @override
  void dispose() {
    _tabController.dispose();
    _searchController.dispose();
    super.dispose();
  }

  String _formatSnippetTime(DateTime dt) {
    final now = DateTime.now();
    if (now.difference(dt).inDays == 0 && now.day == dt.day) {
      return DateFormat('hh:mm a').format(dt);
    }
    if (now.difference(dt).inDays < 7) {
      return DateFormat('E, hh:mm a').format(dt);
    }
    return DateFormat('dd/MM').format(dt);
  }

  @override
  Widget build(BuildContext context) {
    final eco = context.watch<EcosystemProvider>();
    final activeEmpId = eco.activeEmpId;
    final currentEmp = eco.currentEmployee;

    // Filter peers excluding currently active logged-in user
    final peers = eco.employees.where((e) {
      final matchesQuery = _searchQuery.isEmpty ||
          e.name.toLowerCase().contains(_searchQuery.toLowerCase()) ||
          e.role.toLowerCase().contains(_searchQuery.toLowerCase()) ||
          e.dept.toLowerCase().contains(_searchQuery.toLowerCase());
      return e.id != activeEmpId && matchesQuery;
    }).toList();

    // Sort peers: prioritize those with unread messages or recent messages
    peers.sort((a, b) {
      final unreadA = eco.getUnreadChatCountFor(a.id);
      final unreadB = eco.getUnreadChatCountFor(b.id);
      if (unreadA != unreadB) return unreadB.compareTo(unreadA);

      final lastA = eco.getLastMessageWith(a.id);
      final lastB = eco.getLastMessageWith(b.id);
      if (lastA != null && lastB != null) {
        return lastB.timestamp.compareTo(lastA.timestamp);
      }
      if (lastA != null) return -1;
      if (lastB != null) return 1;
      return a.name.compareTo(b.name);
    });

    final allHandsLast = eco.getLastMessageWith('ALL_HANDS');
    final allHandsUnread = eco.getUnreadChatCountFor('ALL_HANDS');

    return Scaffold(
      backgroundColor: const Color(0xFFF8FAFC),
      appBar: MnAppBar(
        title: 'Team Chat',
        subtitle: currentEmp.straightCutRole.isNotEmpty
            ? '${currentEmp.name} • ${currentEmp.straightCutRole}'
            : currentEmp.name,
        onBack: widget.onClose == null
            ? null
            : () {
                if (Navigator.of(context).canPop()) {
                  Navigator.pop(context);
                } else {
                  widget.onClose?.call();
                }
              },
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(48),
          child: Container(
            color: Colors.white,
            child: TabBar(
              controller: _tabController,
              indicatorColor: AppColors.magentaPrimary,
              labelColor: AppColors.magentaPrimary,
              unselectedLabelColor: const Color(0xFF64748B),
              tabs: [
                Tab(
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.chat_bubble_outline_rounded, size: 15),
                      const SizedBox(width: 5),
                      const Flexible(child: Text('Conversations', overflow: TextOverflow.ellipsis)),
                      if (eco.unreadTotalChatCount > 0) ...[
                        const SizedBox(width: 5),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                          decoration: const BoxDecoration(
                            color: Color(0xFFEF4444),
                            shape: BoxShape.circle,
                          ),
                          child: Text(
                            '${eco.unreadTotalChatCount}',
                            style: const TextStyle(fontSize: 12, color: Colors.white, fontWeight: FontWeight.bold),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                Tab(
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.people_outline_rounded, size: 16),
                      const SizedBox(width: 5),
                      Flexible(child: Text('Workforce (${peers.length})', overflow: TextOverflow.ellipsis)),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
      body: Column(
        children: [
          // Search Bar
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 6),
            child: Container(
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: const Color(0xFFE2E8F0)),
                boxShadow: const [
                  BoxShadow(
                    color: Color(0x06000000),
                    blurRadius: 6,
                    offset: Offset(0, 2),
                  ),
                ],
              ),
              child: TextField(
                controller: _searchController,
                style: const TextStyle(fontSize: 13),
                decoration: InputDecoration(
                  hintText: 'Search colleagues by name, role or dept...',
                  hintStyle: const TextStyle(fontSize: 12.5, color: Color(0xFF94A3B8)),
                  prefixIcon: const Icon(Icons.search_rounded, size: 20, color: Color(0xFF94A3B8)),
                  suffixIcon: _searchQuery.isNotEmpty
                      ? IconButton(
                          tooltip: 'Clear',
                          icon: const Icon(Icons.clear, size: 18, color: Color(0xFF94A3B8)),
                          onPressed: () {
                            _searchController.clear();
                            setState(() => _searchQuery = '');
                          },
                        )
                      : null,
                  border: InputBorder.none,
                  contentPadding: const EdgeInsets.symmetric(vertical: 11),
                ),
                onChanged: (val) => setState(() => _searchQuery = val.trim()),
              ),
            ),
          ),

          Expanded(
            child: TabBarView(
              controller: _tabController,
              children: [
                // 1. Conversations List (All-Hands Pinned + Recent Chats)
                ListView(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                  children: [
                    // Groups waiting for an answer come first.
                    for (final g in eco.chatInvites)
                      Padding(padding: const EdgeInsets.only(bottom: 10), child: ChatInviteCard(group: g)),
                    // Pinned: MN All-Hands Workforce Group Chat
                    _buildAllHandsCard(context, allHandsLast, allHandsUnread, eco.hasUnreadMention('ALL_HANDS')),
                    // HR still opens it when taken out, to choose the people.
                    if (eco.iAmInDailyReports || eco.canChooseReportPeople) ...[
                      const SizedBox(height: 10),
                      _buildReportGroupCard(context, eco),
                    ],
                    for (final g in eco.myChatGroups)
                      if (_searchQuery.isEmpty || g.name.toLowerCase().contains(_searchQuery.toLowerCase()))
                        Padding(padding: const EdgeInsets.only(top: 10), child: _buildGroupCard(context, eco, g)),
                    if (eco.canMakeChatGroups)
                      Padding(
                        padding: const EdgeInsets.only(top: 10),
                        child: OutlinedButton.icon(
                          key: const Key('new_chat_group'),
                          style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(46)),
                          onPressed: () => Navigator.push(
                              context, MaterialPageRoute(builder: (_) => const NewChatGroupScreen())),
                          icon: const Icon(Icons.group_add_rounded),
                          label: const Text('New group'),
                        ),
                      ),
                    const SizedBox(height: 12),

                    const Padding(
                      padding: EdgeInsets.symmetric(horizontal: 4, vertical: 4),
                      child: Text(
                        'DIRECT CONVERSATIONS',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                          color: Color(0xFF94A3B8),
                          letterSpacing: 0.8,
                        ),
                      ),
                    ),

                    if (peers.isEmpty)
                      Padding(
                        padding: const EdgeInsets.all(28),
                        child: Center(
                          child: Text(
                            _searchQuery.isNotEmpty ? 'No colleagues match "$_searchQuery"' : 'No conversations yet',
                            style: const TextStyle(fontSize: 13, color: Color(0xFF64748B)),
                          ),
                        ),
                      )
                    else
                      ...peers.map((peer) {
                        final lastMsg = eco.getLastMessageWith(peer.id);
                        final unreadCount = eco.getUnreadChatCountFor(peer.id);
                        final hasMention = eco.hasUnreadMention(peer.id);
                        return _buildPeerChatCard(context, peer, lastMsg, unreadCount, hasMention);
                      }),
                  ],
                ),

                // 2. Workforce Directory (All team members with quick Chat button)
                ListView.separated(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                  itemCount: peers.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 8),
                  itemBuilder: (context, index) {
                    final emp = peers[index];
                    return _buildDirectoryCard(context, emp);
                  },
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// The automatic "Daily Report / To-Do Updates" group (posts at 9 PM).
  Widget _buildReportGroupCard(BuildContext context, EcosystemProvider eco) {
    const id = ChatMessage.dailyReportsId;
    final last = eco.getLastMessageWith(id);
    final unread = eco.getUnreadChatCountFor(id);
    final muted = eco.isChatMuted(id);
    return InkWell(
      key: const Key('open_daily_report_group'),
      onTap: () => Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => const DailyReportsScreen()),
      ),
      borderRadius: BorderRadius.circular(16),
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          gradient: const LinearGradient(
            colors: [Color(0xFFECFDF5), Colors.white],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: const Color(0xFFA7F3D0), width: 1.2),
        ),
        child: Row(
          children: [
            Container(
              width: 46,
              height: 46,
              decoration: const BoxDecoration(
                gradient: LinearGradient(colors: [Color(0xFF047857), Color(0xFF0F766E)]),
                shape: BoxShape.circle,
              ),
              child: const Icon(Icons.assignment_turned_in_rounded, color: Colors.white, size: 22),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          '📋 ${EcosystemProvider.dailyReportsGroupName}',
                          style: GoogleFonts.outfit(fontSize: 13.5, fontWeight: FontWeight.bold, color: AppColors.textDark),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      if (muted)
                        const Padding(
                          padding: EdgeInsets.only(left: 4),
                          child: Icon(Icons.notifications_off_rounded, size: 15, color: Color(0xFF94A3B8)),
                        ),
                      if (last != null) ...[
                        const SizedBox(width: 6),
                        Text(_formatSnippetTime(last.timestamp),
                            style: const TextStyle(fontSize: 12.5, color: Color(0xFF94A3B8))),
                      ],
                    ],
                  ),
                  const SizedBox(height: 3),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          last != null
                              ? last.text.split(String.fromCharCode(10)).first
                              : "Everyone's to-do report arrives here at 9:00 PM",
                          style: TextStyle(
                            fontSize: 12.5,
                            color: unread > 0 ? AppColors.textDark : const Color(0xFF64748B),
                            fontWeight: unread > 0 ? FontWeight.w600 : FontWeight.normal,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      if (unread > 0) ...[
                        const SizedBox(width: 5),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                          decoration: BoxDecoration(
                            color: muted ? const Color(0xFF94A3B8) : const Color(0xFF10B981),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Text('$unread',
                              style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.bold, color: Colors.white)),
                        ),
                      ],
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// One of the groups the CEO made.
  Widget _buildGroupCard(BuildContext context, EcosystemProvider eco, ChatGroup g) {
    final last = eco.getLastMessageWith(g.id);
    final unread = eco.getUnreadChatCountFor(g.id);
    final muted = eco.isChatMuted(g.id);
    return KitCard(
      key: Key('chat_group_${g.id}'),
      onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => chatGroupPage(g))),
      padding: const EdgeInsets.all(14),
      child: Row(
        children: [
          Container(
            width: 46,
            height: 46,
            decoration: const BoxDecoration(
              gradient: LinearGradient(colors: [Color(0xFF4338CA), Color(0xFF7C3AED)]),
              shape: BoxShape.circle,
            ),
            child: const Icon(Icons.groups_2_rounded, color: Colors.white, size: 24),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(child: Text(g.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: kitTitle(13.5))),
                    if (muted)
                      const Padding(
                        padding: EdgeInsets.only(left: 4),
                        child: Icon(Icons.notifications_off_rounded, size: 15, color: Color(0xFF94A3B8)),
                      ),
                    if (last != null) ...[
                      const SizedBox(width: 6),
                      Text(_formatSnippetTime(last.timestamp), style: kitBody(12.5)),
                    ],
                  ],
                ),
                const SizedBox(height: 3),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        last != null
                            ? '${last.senderName.split(' ').first}: ${last.text}'
                            : '${g.members.length} in the group'
                                '${g.invited.isEmpty ? '' : ' · ${g.invited.length} not answered yet'}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: unread > 0 ? kitTitle(12.5) : kitBody(12.5),
                      ),
                    ),
                    if (unread > 0) ...[
                      const SizedBox(width: 6),
                      KitPill('$unread', muted ? const Color(0xFF94A3B8) : const Color(0xFF10B981), solid: true),
                    ],
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildAllHandsCard(
      BuildContext context, ChatMessage? lastMsg, int unreadCount, bool hasMention) {
    return InkWell(
      onTap: () {
        Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => const ChatConversationScreen(
              peerId: 'ALL_HANDS',
              peerName: 'MN All-Hands Workforce',
              peerRole: 'CEO, HR, TL & All Employees',
              peerInitials: 'ALL',
              isGroup: true,
            ),
          ),
        );
      },
      borderRadius: BorderRadius.circular(16),
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          gradient: const LinearGradient(
            colors: [Color(0xFFFFFBEB), Colors.white],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: const Color(0xFFFDE68A), width: 1.2),
          boxShadow: [
            BoxShadow(
              color: const Color(0xFFB45309).withOpacity(0.08),
              blurRadius: 8,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        child: Row(
          children: [
            Container(
              width: 46,
              height: 46,
              decoration: const BoxDecoration(
                gradient: LinearGradient(
                  colors: [Color(0xFF881337), Color(0xFFB45309)],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
                shape: BoxShape.circle,
              ),
              child: const Icon(Icons.groups_rounded, color: Colors.white, size: 24),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Flexible(
                        child: Text(
                          '🏛️ MN All-Hands Workforce',
                          style: GoogleFonts.outfit(
                            fontSize: 13.5,
                            fontWeight: FontWeight.bold,
                            color: AppColors.textDark,
                          ),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      if (lastMsg != null)
                        Text(
                          _formatSnippetTime(lastMsg.timestamp),
                          style: const TextStyle(fontSize: 12.5, color: Color(0xFF94A3B8)),
                        ),
                    ],
                  ),
                  const SizedBox(height: 3),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          lastMsg != null
                              ? '${lastMsg.senderName.split(" ").first}: ${lastMsg.text}'
                              : 'Universal team collaboration channel for all roles',
                          style: TextStyle(
                            fontSize: 12.5,
                            color: unreadCount > 0 ? AppColors.textDark : const Color(0xFF64748B),
                            fontWeight: unreadCount > 0 ? FontWeight.w600 : FontWeight.normal,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      if (hasMention) ...[
                        const SizedBox(width: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                          decoration: BoxDecoration(
                            color: const Color(0xFFDCFCE7),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: const Color(0xFF10B981), width: 1.0),
                          ),
                          child: const Text(
                            '@',
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w900,
                              color: Color(0xFF059669),
                            ),
                          ),
                        ),
                      ],
                      if (unreadCount > 0) ...[
                        const SizedBox(width: 5),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                          decoration: BoxDecoration(
                            color: const Color(0xFF10B981),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Text(
                            '$unreadCount',
                            style: const TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.bold,
                              color: Colors.white,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildPeerChatCard(
      BuildContext context, Employee peer, ChatMessage? lastMsg, int unreadCount, bool hasMention) {
    final initials = peer.name.trim().isNotEmpty
        ? peer.name.trim().split(RegExp(r'\s+')).where((p) => p.isNotEmpty).map((p) => p[0]).take(2).join().toUpperCase()
        : '?';

    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: unreadCount > 0 ? AppColors.magentaPrimary.withOpacity(0.4) : const Color(0xFFE2E8F0),
          width: unreadCount > 0 ? 1.2 : 0.9,
        ),
        boxShadow: const [
          BoxShadow(
            color: Color(0x06000000),
            blurRadius: 6,
            offset: Offset(0, 2),
          ),
        ],
      ),
      child: Material(type: MaterialType.transparency, child: ListTile(
        onTap: () {
          Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) => ChatConversationScreen(
                peerId: peer.id,
                peerName: peer.name,
                peerRole: peer.straightCutRole,
                peerInitials: initials,
              ),
            ),
          );
        },
        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
        leading: EmployeeAvatar(crownFor: peer.id, avatar: peer.avatar, initials: initials, size: 44),
        title: Text(
          peer.name,
          style: GoogleFonts.outfit(
            fontSize: 13.5,
            fontWeight: unreadCount > 0 ? FontWeight.bold : FontWeight.w600,
            color: AppColors.textDark,
          ),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        subtitle: Padding(
          padding: const EdgeInsets.only(top: 2),
          child: Text(
            lastMsg != null ? lastMsg.text : 'Tap to start a direct chat',
            style: TextStyle(
              fontSize: 12.5,
              color: unreadCount > 0 ? AppColors.textDark : const Color(0xFF64748B),
              fontWeight: unreadCount > 0 ? FontWeight.w600 : FontWeight.normal,
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        trailing: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            if (lastMsg != null)
              Text(
                _formatSnippetTime(lastMsg.timestamp),
                style: TextStyle(
                  fontSize: 12.5,
                  color: unreadCount > 0 ? const Color(0xFF10B981) : const Color(0xFF94A3B8),
                  fontWeight: unreadCount > 0 ? FontWeight.bold : FontWeight.normal,
                ),
              ),
            const SizedBox(height: 4),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (context.watch<EcosystemProvider>().isChatMuted(peer.id))
                  const Padding(
                    padding: EdgeInsets.only(right: 4),
                    child: Icon(Icons.notifications_off_rounded, size: 14, color: Color(0xFF94A3B8)),
                  ),
                if (hasMention)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                    margin: const EdgeInsets.only(right: 4),
                    decoration: BoxDecoration(
                      color: const Color(0xFFDCFCE7),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: const Color(0xFF10B981), width: 1.0),
                    ),
                    child: const Text(
                      '@',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w900,
                        color: Color(0xFF059669),
                      ),
                    ),
                  ),
                if (unreadCount > 0)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    decoration: BoxDecoration(
                      color: const Color(0xFF10B981),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      '$unreadCount',
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                        color: Colors.white,
                      ),
                    ),
                  )
                else if (!hasMention)
                  const Icon(Icons.arrow_forward_ios_rounded, size: 12, color: Color(0xFF94A3B8)),
              ],
            ),
          ],
        ),
      )),
    );
  }

  Widget _buildDirectoryCard(BuildContext context, Employee emp) {
    final initials = emp.name.isNotEmpty
        ? emp.name.trim().split(RegExp(r'\s+')).where((p) => p.isNotEmpty).map((p) => p[0]).take(2).join().toUpperCase()
        : '??';

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFE2E8F0)),
        boxShadow: const [
          BoxShadow(
            color: Color(0x06000000),
            blurRadius: 4,
            offset: Offset(0, 1),
          ),
        ],
      ),
      child: Row(
        children: [
          PersonAvatar(empId: emp.id, name: emp.name, size: 40),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  emp.name,
                  style: GoogleFonts.outfit(
                    fontSize: 13.5,
                    fontWeight: FontWeight.bold,
                    color: AppColors.textDark,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  '${emp.straightCutRole} • ${emp.dept}',
                  style: const TextStyle(fontSize: 12, color: Color(0xFF64748B)),
                ),
              ],
            ),
          ),
          ElevatedButton.icon(
            onPressed: () {
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => ChatConversationScreen(
                    peerId: emp.id,
                    peerName: emp.name,
                    peerRole: emp.straightCutRole,
                    peerInitials: initials,
                  ),
                ),
              );
            },
            icon: const Icon(Icons.chat_bubble_outline_rounded, size: 13, color: Colors.white),
            label: const Text('Chat', style: TextStyle(fontSize: 12.5, color: Colors.white, fontWeight: FontWeight.bold)),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.magentaPrimary,
              elevation: 0,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
            ),
          ),
        ],
      ),
    );
  }
}
