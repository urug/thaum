# Examples

The `examples/` directory has runnable demos of the sigils plus a few composed apps:

```bash
bundle exec ruby examples/hello_world.rb     # Thaum.app quick start
bundle exec ruby examples/counter.rb         # minimal app with a custom Sigil
bundle exec ruby examples/picker.rb          # Select with type-to-filter and fuzzy matching
bundle exec ruby examples/todo.rb            # TextInput + custom list + button
bundle exec ruby examples/stopwatch.rb       # on_tick driven
bundle exec ruby examples/progress_bar.rb    # bars with a label or percent centered over them
bundle exec ruby examples/scheduler.rb       # after / every timers
bundle exec ruby examples/mouse.rb           # click and scroll-wheel handling
bundle exec ruby examples/button_mouse.rb    # Button hover / pressed states
bundle exec ruby examples/checkbox.rb        # checkboxes, and Checkbox drawn as an on/off switch
bundle exec ruby examples/overlay.rb         # stacked confirm dialogs that return a result
bundle exec ruby examples/theme_picker.rb    # browse the built-in themes on live widgets
bundle exec ruby examples/layout_demo.rb     # nested Layout DSL + border junctions
bundle exec ruby examples/octagram_picker.rb # picker packaged as an Octagram
bundle exec ruby examples/keyed_members.rb   # member(key) keeps state across repartitions
bundle exec ruby examples/codex.rb           # pages, history, navigating by events
bundle exec ruby examples/panel.rb           # Panel borders, joined junctions, Tab between Panels, arrows inside
bundle exec ruby examples/tree_view.rb       # TreeView over a static project layout
bundle exec ruby examples/tree_view_async.rb # TreeView children listed by a background Action
bundle exec ruby examples/scrollbar.rb       # scrollbars on ScrollView, Table, TreeView, LogView
bundle exec ruby examples/directory_tree.rb  # filesystem tree: icons, dotfiles, unreadable dirs and broken links
```

Per-sigil demos: `text.rb`, `text_input.rb`, `text_area.rb`, `select.rb`, `radio_group.rb`, `multi_select.rb`, `checkbox.rb`, `tabs.rb`, `spinner.rb`, `progress_bar.rb`, `scroll_view.rb`, `table.rb`, `status_bar.rb`, `log_view.rb`, `rule.rb` (`Button` is covered by `button_mouse.rb`).

The `Thaum.log` dev log console (`examples/log_reader.rb` + `examples/log_generator.rb`) is documented in [logging.md](logging.md).

