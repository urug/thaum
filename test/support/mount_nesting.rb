# frozen_string_literal: true

# A form whose parts depend on mount nesting: a FormPanel builds its draft
# in on_mount, and each of its fields reads that draft from its own
# on_mount. Every node logs [:mount, name] and [:unmount, name] to a shared
# log, which the assertions below index into. They compare an enclosing
# node with the nodes inside it, never siblings with each other.
module MountNesting
  # A TextInput that takes its starting value from its panel's draft.
  class DraftField < Thaum::TextInput
    attr_reader :name, :seen_draft

    def initialize(name, key, panel, log)
      super()
      @name  = name
      @key   = key
      @panel = panel
      @log   = log
    end

    def on_mount
      @log << [:mount, @name]
      @seen_draft = @panel.draft
      self.value = @seen_draft.fetch(@key) if @seen_draft
    end

    def on_unmount = @log << [:unmount, @name]
  end

  # Builds @draft in on_mount; its fields read it from theirs.
  class FormPanel
    include Thaum::Octagram

    attr_reader :name, :draft, :fields

    def initialize(name, log)
      @name   = name
      @log    = log
      @fields = %i[title body].map { |key| DraftField.new(:"#{name}_#{key}", key, self, log) }
    end

    def on_mount
      @log << [:mount, @name]
      @draft = { title: "Untitled", body: "" }
    end

    def on_unmount = @log << [:unmount, @name]

    def partition
      fields = @fields
      vertical { fields.each { |field| region(height: 1) { field } } }
    end
  end

  # An Octagram around a FormPanel, so one Octagram sits inside another.
  class Section
    include Thaum::Octagram

    attr_reader :name, :panel

    def initialize(name, log)
      @name  = name
      @log   = log
      @panel = FormPanel.new(:"#{name}_panel", log)
    end

    def on_mount   = @log << [:mount, @name]
    def on_unmount = @log << [:unmount, @name]

    def partition
      panel = @panel
      vertical { region(height: 2) { panel } }
    end
  end

  # Names of a Section and everything inside it, outermost first.
  def section_names(section)
    [section.name, section.panel.name, *section.panel.fields.map(&:name)]
  end

  # `outer` mounted, and before each of `inner`.
  def assert_mounts_inside(log, outer:, inner:)
    outer_at = log.index([:mount, outer])

    refute_nil outer_at, "#{outer} never mounted: #{log.inspect}"
    Array(inner).each do |name|
      at = log.index([:mount, name])

      refute_nil at, "#{name} never mounted: #{log.inspect}"
      assert_operator outer_at, :<, at, "#{outer} must mount before #{name}: #{log.inspect}"
    end
  end

  # `outer` unmounted, and after each of `inner`.
  def assert_unmounts_outside(log, outer:, inner:)
    outer_at = log.index([:unmount, outer])

    refute_nil outer_at, "#{outer} never unmounted: #{log.inspect}"
    Array(inner).each do |name|
      at = log.index([:unmount, name])

      refute_nil at, "#{name} never unmounted: #{log.inspect}"
      assert_operator at, :<, outer_at, "#{outer} must unmount after #{name}: #{log.inspect}"
    end
  end

  # Every Octagram in the Section mounted before the nodes inside it, and
  # each field read the draft its panel built.
  def assert_section_mounted_outside_in(log, section)
    panel = section.panel

    assert_mounts_inside(log, outer: section.name, inner: section_names(section).drop(1))
    assert_mounts_inside(log, outer: panel.name, inner: panel.fields.map(&:name))
    panel.fields.each do |field|
      assert_same panel.draft, field.seen_draft, "#{field.name} mounted before its panel built the draft"
    end
  end
end
