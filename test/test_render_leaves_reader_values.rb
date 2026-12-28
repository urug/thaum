# frozen_string_literal: true

require "test_helper"

# A value a reader or an Event gets never depends on how many frames have
# happened, so render never writes it (docs/domain/invariants.md). Every
# stock Sigil with a value reader runs a scenario of changes twice, drawn
# once at the start both times, and with two more frames after every step
# the second time; its readers and the Event Enter emits must come out the
# same. Comparing readers around a single render can't do this: the readers
# clamp, so a render that writes back the clamped cursor after an in-place
# shrink changes nothing a reader shows until the items grow back. Every
# other stock Sigil and Octagram says why it needs no scenario.
class TestRenderLeavesReaderValues < Minitest::Test
  # The readers invariants.md names, plus Tabs#active. A reader that takes
  # an argument (MultiSelect#checked?) is covered by the one without.
  READERS = %i[value cursor current chosen checked checked? active].freeze

  # Every frame is the same size, so input that reads a recorded size (Page
  # Down) sees the same size in both runs.
  WIDTH  = 12
  HEIGHT = 3

  Scenario = Struct.new(:name, :klass, :build, :steps, keyword_init: true)

  def self.key(name, **mods) = Thaum::KeyEvent.new(key: name, **mods)

  def self.numbered(prefix, count) = (1..count).map { "#{prefix}#{_1}" }

  def self.table_rows = numbered("r", 20).map { [_1] }

  def self.tree
    Thaum::TreeView.from_hash("src" => { "lib" => { "a.rb" => nil, "b.rb" => nil }, "main.rb" => nil },
                              "test" => { "t.rb" => nil }, "README" => nil)
  end

  # A TreeView with its cursor on src/lib/a.rb.
  def self.on_a_rb
    view = Thaum::TreeView.new(roots: tree)
    view.current = lib_of(view).children[0]
    view
  end

  def self.lib_of(view) = view.roots[0].children[0]

  SHRINK_AND_REGROW = lambda do |list, keep, full|
    [->(s) { list.call(s).slice!(keep..) }, ->(s) { list.call(s).replace(full) }]
  end

  SCENARIOS = [
    Scenario.new(name: "Table in-place shrink and regrowth", klass: Thaum::Table,
                 build: -> { Thaum::Table.new(headers: %w[N], rows: table_rows).tap { _1.on_key(key(:end)) } },
                 steps: SHRINK_AND_REGROW.call(:rows.to_proc, 5, table_rows)),
    Scenario.new(name: "Select in-place shrink and regrowth", klass: Thaum::Select,
                 build: -> { Thaum::Select.new(items: numbered("i", 10), cursor: 9) },
                 steps: SHRINK_AND_REGROW.call(:items.to_proc, 3, numbered("i", 10))),
    Scenario.new(name: "filtered Select in-place shrink and regrowth", klass: Thaum::Select,
                 build: lambda {
                   Thaum::Select.new(items: numbered("i", 10), filter: true).tap do |s|
                     s.on_key(key("i"))
                     9.times { s.on_key(key(:down)) }
                   end
                 },
                 steps: SHRINK_AND_REGROW.call(:items.to_proc, 3, numbered("i", 10))),
    Scenario.new(name: "RadioGroup in-place shrink and regrowth", klass: Thaum::RadioGroup,
                 build: -> { Thaum::RadioGroup.new(items: numbered("i", 10), chosen: 9) },
                 steps: SHRINK_AND_REGROW.call(:items.to_proc, 3, numbered("i", 10))),
    Scenario.new(name: "MultiSelect in-place shrink and regrowth", klass: Thaum::MultiSelect,
                 build: -> { Thaum::MultiSelect.new(items: numbered("i", 10), checked: [1, 8], cursor: 9) },
                 steps: SHRINK_AND_REGROW.call(:items.to_proc, 3, numbered("i", 10))),
    Scenario.new(name: "Tabs in-place shrink and regrowth", klass: Thaum::Tabs,
                 build: -> { Thaum::Tabs.new(labels: %w[one two three four], active: 3) },
                 steps: SHRINK_AND_REGROW.call(:labels.to_proc, 2, %w[one two three four])),
    Scenario.new(name: "TreeView cursor Node removed in place and put back", klass: Thaum::TreeView,
                 build: -> { on_a_rb },
                 steps: [
                   ->(v) { lib_of(v).children.shift.then { |a| v.define_singleton_method(:removed) { a } } },
                   :invalidate_rows.to_proc,
                   ->(v) { lib_of(v).children.unshift(v.removed) },
                   :invalidate_rows.to_proc
                 ]),
    Scenario.new(name: "TreeView cursor Node moved in place, then removed", klass: Thaum::TreeView,
                 build: -> { on_a_rb },
                 steps: [
                   ->(v) { v.roots[0].children.push(lib_of(v).children.shift) },
                   :invalidate_rows.to_proc,
                   ->(v) { v.roots[0].children.pop },
                   :invalidate_rows.to_proc
                 ]),
    Scenario.new(name: "Checkbox set indeterminate and back", klass: Thaum::Checkbox,
                 build: -> { Thaum::Checkbox.new(checked: true, label: "a long label") },
                 steps: [->(c) { c.indeterminate = true }, ->(c) { c.indeterminate = false }]),
    Scenario.new(name: "ProgressBar set past the end", klass: Thaum::ProgressBar,
                 build: -> { Thaum::ProgressBar.new(value: 0.5, label: "half") },
                 steps: [->(p) { p.value = 1.7 }]),
    Scenario.new(name: "ProgressBar set before the start", klass: Thaum::ProgressBar,
                 build: -> { Thaum::ProgressBar.new(value: 0.5, label: "half") },
                 steps: [->(p) { p.value = -0.3 }]),
    Scenario.new(name: "TextInput wider than its frame", klass: Thaum::TextInput,
                 build: -> { Thaum::TextInput.new(value: "a value much wider than the frame") },
                 steps: [->(t) { t.on_key(key(:home)) }, ->(t) { 3.times { t.on_key(key(:right)) } },
                         ->(t) { t.on_key(key(:end)) }]),
    Scenario.new(name: "TextArea taller and wider than its frame", klass: Thaum::TextArea,
                 build: -> { Thaum::TextArea.new(value: numbered("a long line number ", 8).join("\n")) },
                 steps: [->(t) { t.on_key(key(:home, ctrl: true)) }, ->(t) { t.on_key(key(:page_down)) },
                         ->(t) { t.on_key(key(:end)) }, ->(t) { t.on_key(key(:down)) }]),
    Scenario.new(name: "wrapped TextArea moved through its rows", klass: Thaum::TextArea,
                 build: -> { Thaum::TextArea.new(value: numbered("a long wrapped line ", 4).join("\n"), wrap: :word) },
                 steps: [->(t) { t.on_key(key(:home, ctrl: true)) }, ->(t) { 3.times { t.on_key(key(:down)) } },
                         ->(t) { t.on_key(key(:page_down)) }, ->(t) { t.on_key(key(:up)) }])
  ].freeze

  # Stock Sigils and Octagrams that need no scenario: what they report is
  # what they were given, or where they are scrolled to, or pointer state
  # from input, or their render is an includer's own.
  WITHOUT_VALUE_READERS = {
    Thaum::Button => "hovered? and pressed? are pointer state, set by input",
    Thaum::LogView => "lines are what was appended; follow? and the top line are scroll state",
    Thaum::Rule => "draws what it was given",
    Thaum::ScrollView => "rows are what it was given; offset_x and offset_y are scroll state",
    Thaum::Spacer => "draws what it was given",
    Thaum::Spinner => "frame is advanced by on_tick, the advancing half of the rule",
    Thaum::StatusBar => "segments are what it was given",
    Thaum::Text => "content is what it was given",
    Thaum::Panel => "child, title, style, padding and join are what it was given",
    Thaum::Codex => "defines no render, so an includer's render is its own; current_page_name and history " \
                    "change only on a turn or a partition, since paint walks the children recorded at " \
                    "partition and never calls current_page",
    Thaum::Overlay => "defines no render, so an includer's render is its own; its outcome is what conclude is given",
    Thaum::Toaster => "defines no render and has no reader"
  }.freeze

  SIGILS_DIR = File.expand_path("../lib/thaum/sigils", __dir__)

  def test_every_stock_sigil_and_octagram_has_a_scenario_or_says_why_not
    stock = Thaum.constants.select { stock_sigil?(_1) || stock_octagram?(_1) }.map { Thaum.const_get(_1) }
    covered = SCENARIOS.map(&:klass) | WITHOUT_VALUE_READERS.keys
    assert_equal stock.sort_by(&:name), covered.sort_by(&:name)
  end

  SCENARIOS.each do |scenario|
    define_method("test_#{scenario.name.downcase.tr(' -', '__')}_reads_the_same_with_or_without_frames") do
      without, with = [0, 2].map { |frames| run_scenario(scenario, frames_per_step: frames) }
      assert_equal without, with, "#{scenario.name}: readers depend on how many frames happened"
    end
  end

  private

  # Every Octagram Thaum ships, wherever it is defined: Panel, and the
  # modules and classes that include Octagram (Codex, Overlay, Toaster).
  def stock_octagram?(name)
    mod = Thaum.const_get(name)
    mod.is_a?(Module) && mod.include?(Thaum::Octagram)
  end

  def stock_sigil?(name)
    klass = Thaum.const_get(name)
    return false unless klass.is_a?(Class) && klass.include?(Thaum::Sigil)

    Object.const_source_location("Thaum::#{name}").first&.start_with?(SIGILS_DIR)
  end

  def run_scenario(scenario, frames_per_step:)
    sigil = scenario.build.call
    draw(sigil)
    scenario.steps.each do |step|
      step.call(sigil)
      frames_per_step.times { draw(sigil) }
    end
    [readers(sigil), event_from_enter(sigil)]
  end

  def draw(sigil)
    buffer = Thaum::Rendering::Buffer.new(width: WIDTH, height: HEIGHT)
    rect   = Thaum::Rect.new(x: 0, y: 0, width: WIDTH, height: HEIGHT)
    canvas = Thaum::Rendering::Canvas.new(buffer: buffer, rect: rect)
    sigil.render(canvas: canvas, theme: Thaum::Themes[:catppuccin_mocha])
  end

  def readers(sigil)
    READERS.filter_map do |name|
      [name, sigil.public_send(name)] if sigil.respond_to?(name) && sigil.method(name).arity.zero?
    end.to_h
  end

  # What Enter emits (a SelectedEvent, a SubmittedEvent, the key passed on),
  # caught without an App.
  def event_from_enter(sigil)
    emitted = []
    sigil.define_singleton_method(:emit) { |event| emitted << event }
    sigil.on_key(self.class.key(:enter))
    emitted
  end
end
