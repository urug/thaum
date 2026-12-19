# frozen_string_literal: true

module Thaum
  # A composite holding named pages in a fixed order, showing one at a time.
  # Place it in a region like any Octagram. See the README's "Codex" section.
  #
  # Contributors: users `include` this module, so every constant nested in
  # it (or in Trips) is visible unqualified inside their class and hides a
  # top-level constant of the same name. private_constant does not prevent
  # that; it only blocks `Thaum::Codex::X`. Don't add constants here: use a
  # private method, or put the constant somewhere users don't include.
  # Anything that must be here is private_constant unless it is public API.
  # test/codex/test_constants.rb pins the list.
  module Codex
    include Octagram
    include Trips

    def self.included(base)
      if base.include?(Thaum::App)
        raise CodexInAppError, "#{base} includes Thaum::App and cannot also be a Codex; " \
                               "place the Codex as the App's only region instead"
      end

      base.extend(ClassMethods)
    end

    # Raised by change_page when the page turned to could not be shown.
    class TurnFailed < StandardError; end
    private_constant :TurnFailed

    # Most entries `history` keeps; the oldest is dropped past this.
    HISTORY_LIMIT = 100
    private_constant :HISTORY_LIMIT

    # Request events that map straight onto an argument-free verb.
    PLAIN_REQUESTS = {
      TurnNext => :turn_next, TurnPrev => :turn_prev,
      TurnFirst => :turn_first, TurnLast => :turn_last, Back => :back
    }.freeze
    private_constant :PLAIN_REQUESTS

    # --- Queries ---

    def current_page_name = (@current_page_name ||= self.class.page_names.first)

    # The current page instance, built on its first visit.
    def current_page
      name = current_page_name or return
      codex_built_pages[name] ||= build_page(name)
    end

    # Page names, oldest first, excluding the current page.
    def history = codex_history.dup

    def first_page? = at_end?(:first)
    def last_page?  = at_end?(:last)

    # --- Verbs (each returns the new page's name, or nil when it did not turn) ---

    def turn_to(page:, remember: true)
      ensure_page!(page)
      turn(page, push: remember)
    end

    def turn_next  = turn_by(1)
    def turn_prev  = turn_by(-1)
    def turn_first = turn(self.class.page_names.first, push: true)
    def turn_last  = turn(self.class.page_names.last, push: true)

    # Return to the previous history entry. From a page consulted in place,
    # cancel that trip and stay (returns nil).
    def back
      return if cancel_in_place_trip

      navigation do
        dest = pop_back_entry
        go_back_to(dest) if dest
      end
    end

    # Codex request events from a page or the chrome are handled here, ahead
    # of on_event, so an on_event override cannot break navigation. Every
    # other event, and an Answer with no consult open, goes on to on_event.
    def thaum_dispatch_from_child(event)
      return super unless codex_request?(event)

      Thaum.safe_invoke("#{self.class} #{event.class.name.split('::').last} request") { handle_request(event) }
    end

    # Framework-internal, asked by App#thaum_refocus when the focused Sigil left
    # the tree. When it left with one of this Codex's pages and another page
    # is now shown, remember it as the left page's focus and return the
    # shown page's: its remembered Sigil if still there, else its first
    # focusable. Otherwise nil, and the App's usual rule applies. Asking at
    # refocus time, not at turn time, keeps it right when a turn's
    # repartition is deferred or a modal holds the focus.
    # page_holding reads each built page's thaum_subtree_leaves as of its last
    # partition. That is deliberate: a page just turned away is detached
    # but still lists the lost Sigil, which is how the left page is found.
    # It fails only if one Sigil instance is shared by two pages; then the
    # wrong page could claim.
    def thaum_claim_focus(lost)
      left  = page_holding(lost) or return
      shown = shown_page_name
      return if shown.nil? || shown == left

      codex_page_focus[left] = lost
      focus_target(shown)
    end

    # Framework-internal: records a failed pass of this Codex, so the turn
    # that asked for it can be rolled back (see change_page).
    def thaum_partition_or_restore(rect)
      super.tap { |result| @codex_failed_turn = @codex_turn_serial if result.nil? }
    end

    # --- Hooks ---

    # Runs after every turn, before TurnedEvent is emitted. Override to
    # update chrome.
    def on_turned(from:, to:); end

    # The default background: the current page filling the Codex's rect.
    def partition
      vertical { region(height: :fill) { current_page } }
    end

    private

    def codex_built_pages = (@codex_built_pages ||= {})
    def codex_history     = (@codex_history ||= [])

    def codex_request?(event)
      return consulting? if event.is_a?(Answer)

      event.is_a?(TurnTo) || event.is_a?(Consult) || PLAIN_REQUESTS.key?(event.class)
    end

    def handle_request(event)
      case event
      when TurnTo  then turn_to(page: event.page, remember: event.remember)
      when Consult then consult(page: event.page, on_cancel: event.on_cancel, &event.callback)
      when Answer  then answer(event.value)
      else              public_send(PLAIN_REQUESTS.fetch(event.class))
      end
    end

    def codex_page_focus = (@codex_page_focus ||= {})

    def page_holding(sigil)
      codex_built_pages.each do |name, page|
        return name if page.equal?(sigil)
        return name if page.is_a?(Layout) && (page.thaum_subtree_leaves || []).any? { |s| s.equal?(sigil) }
      end
      nil
    end

    # The built page that is mounted now (a page out of sight is unmounted).
    def shown_page_name = codex_built_pages.find { |_, page| page.thaum_mounted }&.first

    def focus_target(name)
      remembered = codex_page_focus[name]
      return remembered if remembered && focusable_here?(remembered)

      page = codex_built_pages[name]
      page.is_a?(Sigil) ? (page if page.focusable?) : page.thaum_first_focusable_leaf
    end

    def focusable_here?(sigil)
      sigil.focusable? && (@thaum_app&.thaum_leaf_sigils || []).any? { |s| s.equal?(sigil) }
    end

    def build_page(name)
      source = self.class.codex_page_table.fetch(name)
      source.is_a?(Proc) ? instance_exec(&source) : source.new
    end

    def ensure_page!(name)
      names = self.class.page_names
      return if names.include?(name)

      raise MissingPageError, "#{self.class.codex_label} has no page #{name.inspect}; " \
                              "declared pages: #{names.inspect}"
    end

    def at_end?(which)
      names = self.class.page_names
      !self.class.wraps_around? && !names.empty? && current_page_name == names.public_send(which)
    end

    def turn_by(delta)
      names = self.class.page_names
      idx = names.index(current_page_name) or return
      target = idx + delta
      target %= names.size if self.class.wraps_around?
      return unless target.between?(0, names.size - 1)

      turn(names[target], push: true)
    end

    # The newest history entry for a page other than the one shown; entries
    # for the shown page (left by remember: false) are dropped on the way.
    def pop_back_entry
      codex_history.pop while !codex_history.empty? && codex_history.last == current_page_name
      codex_history.pop
    end

    def go_back_to(dest)
      left = trips_left_for(dest)
      # Back to the consulter: history as it was before the consult.
      @codex_history = left.last.history if left.last&.from == dest
      change_page(current_page_name, dest, push: false)
      cancel_trips(left)
      dest
    end

    def turn(dest, push:)
      return if dest.nil? || dest == current_page_name

      navigation do
        left = trips_left_for(dest)
        change_page(current_page_name, dest, push:)
        cancel_trips(left)
        dest
      end
    end

    # Run a verb's state changes; when the page it turns to fails to show
    # (its factory or partition raised, and the layout was restored), put
    # current page, history and trips back and return nil, with no hook,
    # event or callback run for it.
    def navigation
      saved = [@current_page_name, codex_history.dup, codex_trips.dup]
      yield
    rescue TurnFailed
      @current_page_name, @codex_history, @codex_trips = saved
      nil
    end

    # Make `dest` current and show it. Before the first mount this only sets
    # the start page (shown at once if already laid out, as when App#on_mount
    # picks it): no history, no hook, no event.
    def change_page(from, dest, push:)
      # nil = never mounted; Lifecycle.detach sets false, so a Codex taken
      # out of sight still records history and runs its hook.
      return start_on(dest) if @thaum_mounted.nil?

      push_history(from) if push
      @current_page_name = dest
      show_page(TurnedEvent.new(from:, to: dest))
    end

    def start_on(dest)
      @current_page_name = dest
      repartition
    end

    # Repartition, then run on_turned and emit `turned`. Notices are queued
    # in the order turns were asked for, and run once no turn of this Codex
    # is still repartitioning: a page that turns again from its on_mount (a
    # deferred repartition) is announced after the turn that showed it. A
    # turn made during a context delivery (from an on_update) is announced
    # once that delivery has finished, since emit raises inside it. A
    # failed deferred pass cannot be rolled back from here.
    def show_page(turned)
      serial = @codex_turn_serial = (@codex_turn_serial || 0) + 1
      codex_notices << turned
      repartition_for_turn
      if @codex_failed_turn == serial
        codex_notices.delete(turned)
        announce_turns
        raise TurnFailed
      end
      @thaum_app&.request_render
      announce_turns
    end

    def repartition_for_turn
      @codex_turn_depth = (@codex_turn_depth || 0) + 1
      repartition
    ensure
      @codex_turn_depth -= 1
    end

    def codex_notices = (@codex_notices ||= [])

    def announce_turns
      return if @codex_turn_depth.to_i.positive? || @codex_announcing
      return @thaum_app.thaum_after_update(self) { announce_turns } if @thaum_app&.thaum_in_on_update

      @codex_announcing = true
      while (turned = codex_notices.shift)
        Thaum.safe_invoke("#{self.class}#on_turned") { on_turned(from: turned.from, to: turned.to) }
        emit(turned)
      end
    ensure
      @codex_announcing = false unless @codex_turn_depth.to_i.positive?
    end

    def push_history(name)
      codex_history << name
      codex_history.shift while codex_history.size > HISTORY_LIMIT
    end

    # Page declarations, recorded on the class.
    module ClassMethods
      # Declare pages by class, built with no arguments on first visit.
      def pages(**name_to_class)
        name_to_class.each do |name, klass|
          unless klass.is_a?(Class)
            raise PageDeclarationError,
                  "#{codex_label}.pages #{name.inspect}: expected a Class, got #{klass.inspect}"
          end

          declare_page(name, klass)
        end
      end

      # Declare one page whose instance comes from the block, instance_exec'd
      # on the Codex so it can read the Codex's ivars.
      def page(name, &block)
        raise PageDeclarationError, "#{codex_label}.page #{name.inspect} needs a block" unless block

        declare_page(name, block)
      end

      # Opt in to turn_next / turn_prev wrapping at the ends of the order.
      def wraps_around = (@codex_wraps_around = true)

      def wraps_around?
        return @codex_wraps_around if defined?(@codex_wraps_around)

        superclass.respond_to?(:wraps_around?) && superclass.wraps_around?
      end

      def page_names = codex_page_table.keys

      # Framework-internal: name => Class or Proc, inherited pages first.
      def codex_page_table
        inherited = superclass.respond_to?(:codex_page_table) ? superclass.codex_page_table : {}
        inherited.merge(@codex_pages || {})
      end

      # The class name for error messages (anonymous classes have none).
      def codex_label = name || inspect

      private

      def declare_page(name, source)
        unless name.is_a?(Symbol)
          raise PageDeclarationError, "#{codex_label}: page name #{name.inspect} must be a Symbol"
        end
        raise DuplicatePageError, "#{codex_label} already declares page #{name.inspect}" if codex_page_table.key?(name)

        (@codex_pages ||= {})[name] = source
      end
    end
    private_constant :ClassMethods
  end
end
