import 'package:flutter/material.dart';
import '../../app/state.dart';

class ChannelListEditor extends StatefulWidget {
  const ChannelListEditor({super.key, required this.state, this.id});
  final AppState state;
  final String? id;
  @override
  State<ChannelListEditor> createState() => _ChannelListEditorState();
}

class _ChannelListEditorState extends State<ChannelListEditor> {
  late final _name = TextEditingController(
    text: widget.id == null ? '' : widget.state.listName(widget.id!),
  );
  late final _members = widget.id == null
      ? <String>[]
      : widget.state.listMembers(widget.id!);
  late final _membership = _members.toSet();
  late final _categories = widget.state.categories;
  String _query = '', _category = 'All';
  bool _selectedOnly = false, _saving = false;
  String? _error;
  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _toggle(String id, bool selected) {
    if (selected && _membership.add(id)) _members.add(id);
    if (!selected) {
      _membership.remove(id);
      _members.remove(id);
    }
  }

  Future<void> _save() async {
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.state.saveList(
        widget.id ?? DateTime.now().microsecondsSinceEpoch.toString(),
        _name.text,
        _members,
      );
      if (mounted) Navigator.pop(context);
    } catch (_) {
      if (mounted)
        setState(() {
          _saving = false;
          _error = 'Could not save. Enter a name and check disk space.';
        });
    }
  }

  @override
  Widget build(BuildContext context) {
    final visible = widget.state.channels
        .where(
          (c) =>
              (!_selectedOnly || _membership.contains(c.id)) &&
              (_category == 'All' || c.category == _category) &&
              '${c.name} ${c.category}'.toLowerCase().contains(
                _query.toLowerCase(),
              ),
        )
        .toList();
    if (_selectedOnly) {
      final order = {for (var i = 0; i < _members.length; i++) _members[i]: i};
      visible.sort((a, b) => order[a.id]!.compareTo(order[b.id]!));
    }
    return AlertDialog(
      title: Text(
        widget.id == null ? 'Create channel list' : 'Edit channel list',
      ),
      content: SizedBox(
        width: 600,
        height: 530,
        child: Column(
          children: [
            TextField(
              controller: _name,
              autofocus: true,
              enabled: !_saving,
              decoration: const InputDecoration(
                labelText: 'List name',
                hintText: 'Svenska kanaler',
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              onChanged: (value) => setState(() => _query = value),
              decoration: const InputDecoration(
                labelText: 'Find channels',
                prefixIcon: Icon(Icons.search),
              ),
            ),
            const SizedBox(height: 6),
            DropdownButton<String>(
              isExpanded: true,
              value: _category,
              items: _categories
                  .map(
                    (c) => DropdownMenuItem(
                      value: c,
                      child: Text(c, overflow: TextOverflow.ellipsis),
                    ),
                  )
                  .toList(),
              onChanged: (value) => setState(() => _category = value ?? 'All'),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: Text('${_members.length} selected · show selected only'),
              value: _selectedOnly,
              onChanged: (value) => setState(() => _selectedOnly = value),
            ),
            Row(
              children: [
                TextButton(
                  onPressed: _saving
                      ? null
                      : () => setState(() {
                          for (final c in visible) {
                            _toggle(c.id, true);
                          }
                        }),
                  child: const Text('Add matching'),
                ),
                TextButton(
                  onPressed: _saving
                      ? null
                      : () => setState(() {
                          for (final c in visible) {
                            _toggle(c.id, false);
                          }
                        }),
                  child: const Text('Remove matching'),
                ),
              ],
            ),
            if (_error != null)
              Text(
                _error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            Expanded(
              child: ListView.builder(
                primary: false,
                itemExtent: 64,
                itemCount: visible.length,
                itemBuilder: (_, i) {
                  final c = visible[i];
                  final selected = _membership.contains(c.id);
                  return Row(
                    children: [
                      Expanded(
                        child: CheckboxListTile(
                          contentPadding: EdgeInsets.zero,
                          controlAffinity: ListTileControlAffinity.leading,
                          title: Text(
                            c.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          subtitle: Text(
                            c.category,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          value: selected,
                          onChanged: _saving
                              ? null
                              : (value) => setState(
                                  () => _toggle(c.id, value == true),
                                ),
                        ),
                      ),
                      if (_selectedOnly) ...[
                        IconButton(
                          tooltip: 'Move ${c.name} up',
                          onPressed: _saving || _members.indexOf(c.id) == 0
                              ? null
                              : () => setState(() {
                                  final index = _members.indexOf(c.id);
                                  _members.removeAt(index);
                                  _members.insert(index - 1, c.id);
                                }),
                          icon: const Icon(Icons.arrow_upward),
                        ),
                        IconButton(
                          tooltip: 'Move ${c.name} down',
                          onPressed:
                              _saving ||
                                  _members.indexOf(c.id) == _members.length - 1
                              ? null
                              : () => setState(() {
                                  final index = _members.indexOf(c.id);
                                  _members.removeAt(index);
                                  _members.insert(index + 1, c.id);
                                }),
                          icon: const Icon(Icons.arrow_downward),
                        ),
                      ],
                    ],
                  );
                },
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _saving ? null : _save,
          child: Text(_saving ? 'Saving…' : 'Save list'),
        ),
      ],
    );
  }
}
