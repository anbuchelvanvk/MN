import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/theme/app_colors.dart';
import '../../core/widgets/mn_app_bar.dart';
import '../../core/widgets/pillar_kit.dart';
import '../../models/chat_group_model.dart';
import '../../models/employee_model.dart';
import '../../providers/ecosystem_provider.dart';
import 'chat_conversation_screen.dart';
import 'people_picker.dart';

String _people(int n) => n == 1 ? '1 person' : '$n people';

void _say(BuildContext context, String text) => ScaffoldMessenger.of(context)
  ..hideCurrentSnackBar()
  ..showSnackBar(SnackBar(content: Text(text)));

/// The chat page of one of the CEO's groups.
ChatConversationScreen chatGroupPage(ChatGroup g) => ChatConversationScreen(
      peerId: g.id,
      peerName: g.name,
      peerRole: 'Group',
      peerInitials: g.name.substring(0, 1).toUpperCase(),
      isGroup: true,
    );

Future<bool> _confirm(BuildContext context, String title, String text, String action) async =>
    await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: Text(text),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(
            key: const Key('group_confirm'),
            style: FilledButton.styleFrom(backgroundColor: AppColors.ragRed),
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(action),
          ),
        ],
      ),
    ) ??
    false;

/// The CEO makes a group: a name, and whom to invite.
class NewChatGroupScreen extends StatefulWidget {
  const NewChatGroupScreen({super.key});

  @override
  State<NewChatGroupScreen> createState() => _NewChatGroupScreenState();
}

class _NewChatGroupScreenState extends State<NewChatGroupScreen> {
  final _name = TextEditingController();
  final Set<String> _chosen = {};

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _create(EcosystemProvider eco) {
    final made = eco.createChatGroup(_name.text, _chosen);
    if (made.group == null) return _say(context, made.error!);
    _say(context, 'Group made. ${_people(made.group!.invited.length)} invited.');
    Navigator.pushReplacement(context, MaterialPageRoute(builder: (_) => chatGroupPage(made.group!)));
  }

  @override
  Widget build(BuildContext context) {
    final eco = context.watch<EcosystemProvider>();
    return Scaffold(
      backgroundColor: AppColors.canvas,
      appBar: const MnAppBar(title: 'New group', subtitle: 'People join after they accept'),
      body: PeoplePicker(
        people: eco.invitablePeople,
        selected: _chosen,
        onChanged: () => setState(() {}),
        header: [
          TextField(
            key: const Key('group_name'),
            controller: _name,
            maxLength: 40,
            textCapitalization: TextCapitalization.sentences,
            onChanged: (_) => setState(() {}),
            decoration: const InputDecoration(labelText: 'Group name', border: OutlineInputBorder()),
          ),
          const SizedBox(height: 8),
        ],
      ),
      bottomNavigationBar: PickerDoneBar(
        buttonKey: const Key('group_create'),
        label: _chosen.isEmpty ? 'Choose who to invite' : 'Make group and invite ${_people(_chosen.length)}',
        onPressed: _chosen.isEmpty || _name.text.trim().isEmpty ? null : () => _create(eco),
      ),
    );
  }
}

/// The CEO invites more people to a group.
class InviteToGroupScreen extends StatefulWidget {
  final String groupId;
  const InviteToGroupScreen({super.key, required this.groupId});

  @override
  State<InviteToGroupScreen> createState() => _InviteToGroupScreenState();
}

class _InviteToGroupScreenState extends State<InviteToGroupScreen> {
  final Set<String> _chosen = {};

  @override
  Widget build(BuildContext context) {
    final eco = context.watch<EcosystemProvider>();
    final g = eco.chatGroup(widget.groupId);
    final people = [
      for (final e in eco.invitablePeople)
        if (g != null && !g.isMember(e.id) && !g.isInvited(e.id)) e,
    ];
    return Scaffold(
      backgroundColor: AppColors.canvas,
      appBar: MnAppBar(title: 'Invite people', subtitle: g?.name ?? ''),
      body: people.isEmpty
          ? Center(child: Text('Everyone is already in this group or invited.', style: kitBody(14)))
          : PeoplePicker(people: people, selected: _chosen, onChanged: () => setState(() {})),
      bottomNavigationBar: people.isEmpty
          ? null
          : PickerDoneBar(
              buttonKey: const Key('group_send_invites'),
              label: _chosen.isEmpty ? 'Choose who to invite' : 'Invite ${_people(_chosen.length)}',
              onPressed: _chosen.isEmpty
                  ? null
                  : () {
                      final n = eco.inviteToChatGroup(widget.groupId, _chosen);
                      _say(context, '${_people(n)} invited.');
                      Navigator.pop(context);
                    },
            ),
    );
  }
}

/// Who is in a group, who has not answered yet; the CEO changes it here.
class ChatGroupInfoScreen extends StatelessWidget {
  final String groupId;
  const ChatGroupInfoScreen({super.key, required this.groupId});

  Future<void> _rename(BuildContext context, EcosystemProvider eco, ChatGroup g) async {
    var name = g.name;
    final saved = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Rename group'),
        content: TextFormField(
          key: const Key('group_rename_field'),
          initialValue: g.name,
          maxLength: 40,
          autofocus: true,
          onChanged: (v) => name = v,
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(
              key: const Key('group_rename_save'),
              onPressed: () => Navigator.pop(ctx, name),
              child: const Text('Save')),
        ],
      ),
    );
    if (saved == null || !context.mounted) return;
    final error = eco.renameChatGroup(g.id, saved);
    if (error != null) _say(context, error);
  }

  @override
  Widget build(BuildContext context) {
    final eco = context.watch<EcosystemProvider>();
    final g = eco.chatGroup(groupId);
    if (g == null) {
      return const Scaffold(
        backgroundColor: AppColors.canvas,
        appBar: MnAppBar(title: 'Group'),
        body: Center(child: Text('This group is no longer here.')),
      );
    }
    final boss = eco.canMakeChatGroups;
    final byId = {for (final e in eco.allEmployees) e.id: e};

    List<Widget> section(String title, List<String> ids, String status, {String? action}) {
      final people = [for (final id in ids) byId[id]].whereType<Employee>().toList();
      if (people.isEmpty) return const [];
      return [
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 16, 4, 6),
          child: Text('$title (${people.length})', style: kitTitle(14)),
        ),
        for (final e in people)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: PersonRow(
              key: Key('group_${status}_${e.id}'),
              person: e,
              subtitle: e.id == g.createdBy ? '${e.straightCutDesignation} · made this group' : null,
              trailing: !boss || action == null || e.id == g.createdBy
                  ? null
                  : TextButton(
                      key: Key('group_remove_${e.id}'),
                      onPressed: () async {
                        if (status == 'member' &&
                            !await _confirm(context, 'Remove ${e.name}?',
                                'They leave "${g.name}" and can no longer read it.', 'Remove')) {
                          return;
                        }
                        eco.removeFromChatGroup(g.id, e.id);
                      },
                      child: Text(action),
                    ),
            ),
          ),
      ];
    }

    return Scaffold(
      backgroundColor: AppColors.canvas,
      appBar: MnAppBar(
        title: g.name,
        subtitle: '${_people(g.members.length)} in the group',
        actions: [
          if (boss)
            IconButton(
              key: const Key('group_rename'),
              tooltip: 'Rename group',
              icon: const Icon(Icons.edit_outlined),
              onPressed: () => _rename(context, eco, g),
            ),
        ],
      ),
      body: ListView(
        key: const Key('group_info_list'),
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 28),
        children: [
          if (boss)
            FilledButton.icon(
              key: const Key('group_invite_more'),
              style: FilledButton.styleFrom(
                  backgroundColor: AppColors.primary, minimumSize: const Size.fromHeight(48)),
              onPressed: () => Navigator.push(
                  context, MaterialPageRoute(builder: (_) => InviteToGroupScreen(groupId: g.id))),
              icon: const Icon(Icons.person_add_alt_1_rounded),
              label: const Text('Invite people'),
            ),
          ...section('In the group', g.members, 'member', action: 'Remove'),
          ...section('Invited, not answered yet', g.invited, 'invited', action: 'Cancel'),
          if (boss) ...section('Declined or left', g.declined, 'declined'),
          const SizedBox(height: 20),
          if (boss)
            TextButton.icon(
              key: const Key('group_delete'),
              style: TextButton.styleFrom(foregroundColor: AppColors.ragRed),
              onPressed: () async {
                if (!await _confirm(context, 'Delete "${g.name}"?',
                    'The group and all its messages are deleted for everyone. This cannot be undone.', 'Delete')) {
                  return;
                }
                if (!context.mounted) return;
                // Back to the chat list: this page, then the group's chat.
                final nav = Navigator.of(context)..pop();
                if (nav.canPop()) nav.pop();
                eco.deleteChatGroup(g.id);
              },
              icon: const Icon(Icons.delete_outline_rounded),
              label: const Text('Delete group'),
            )
          else if (g.isMember(eco.activeEmpId))
            TextButton.icon(
              key: const Key('group_leave'),
              style: TextButton.styleFrom(foregroundColor: AppColors.ragRed),
              onPressed: () async {
                if (!await _confirm(context, 'Leave "${g.name}"?',
                    'You will not see its messages any more, unless you are invited again.', 'Leave')) {
                  return;
                }
                if (!context.mounted) return;
                Navigator.pop(context);
                eco.leaveChatGroup(g.id);
              },
              icon: const Icon(Icons.logout_rounded),
              label: const Text('Leave group'),
            ),
        ],
      ),
    );
  }
}

/// An invitation in the chat list: nobody is in a group before accepting.
class ChatInviteCard extends StatelessWidget {
  final ChatGroup group;
  const ChatInviteCard({super.key, required this.group});

  @override
  Widget build(BuildContext context) {
    final eco = context.read<EcosystemProvider>();
    final by = group.createdByName.isEmpty ? 'The CEO' : group.createdByName;
    return KitCard(
      key: Key('group_invite_${group.id}'),
      borderColor: AppColors.primary,
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const KitIcon(Icons.group_add_rounded, AppColors.primary),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(group.name, maxLines: 2, overflow: TextOverflow.ellipsis, style: kitTitle(15)),
                    Text('$by invited you to this group', style: kitBody(12.5)),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  key: Key('group_decline_${group.id}'),
                  onPressed: () => eco.answerChatInvite(group.id, accept: false),
                  child: const Text('Decline'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: FilledButton(
                  key: Key('group_accept_${group.id}'),
                  style: FilledButton.styleFrom(backgroundColor: AppColors.primary),
                  onPressed: () {
                    eco.answerChatInvite(group.id, accept: true);
                    _say(context, 'You are now in "${group.name}".');
                  },
                  child: const Text('Accept'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// The CEO (or HR) ticks who is in the Daily Reports group.
class ReportPeopleScreen extends StatefulWidget {
  const ReportPeopleScreen({super.key});

  @override
  State<ReportPeopleScreen> createState() => _ReportPeopleScreenState();
}

class _ReportPeopleScreenState extends State<ReportPeopleScreen> {
  Set<String>? _in;

  @override
  Widget build(BuildContext context) {
    final eco = context.watch<EcosystemProvider>();
    final people = eco.reportPeople;
    final chosen = _in ??= {
      for (final e in people)
        if (eco.isInDailyReports(e.id)) e.id,
    };
    final n = people.where((e) => chosen.contains(e.id)).length;
    return Scaffold(
      backgroundColor: AppColors.canvas,
      appBar: MnAppBar(title: 'Daily Reports people', subtitle: '$n of ${people.length} in the group'),
      body: PeoplePicker(
        people: people,
        selected: chosen,
        onChanged: () => setState(() {}),
        header: [
          Text(
            'Ticked people are in the group: their to-do report comes in at 9:00 PM and they get their team\'s '
            'reports. Untick someone to take them out.',
            style: kitBody(13.5),
          ),
          const SizedBox(height: 14),
        ],
      ),
      bottomNavigationBar: PickerDoneBar(
        buttonKey: const Key('report_people_save'),
        label: 'Save',
        onPressed: () {
          final error = eco.setDailyReportPeople(chosen);
          _say(context, error ?? 'Saved. ${_people(n)} in the Daily Reports group.');
          if (error == null) Navigator.pop(context);
        },
      ),
    );
  }
}
