# frozen_string_literal: true

module Thaum
  module Concerns
    # Included by App, Sigil and Octagram.
    # Instance side of `key_mapping` / `event_mapping`: looks the event up in
    # the class's tables and runs the bound action, falling back to `on_key` /
    # `on_event` when nothing is bound or the handler calls {#relay}.
    #
    # The tables are rebuilt from the class chain on every delivery rather than
    # cached: a class or ancestor can declare more mappings at any time, and the
    # merge of a handful of entries is cheap next to a keypress.
    module Delivery
      # Inside a mapped handler (method or lambda) of this object
      # (the innermost one running on this thread): abandon it and deliver the
      # event to `on_key` / `on_event` as if it were unmapped. Never consults a
      # parent class's binding for the same chord. Does not return.
      def relay
        owner, tag = Thread.current[:thaum_relay_frames]&.last
        raise Error, "relay called outside a mapped handler" unless owner.equal?(self)

        throw tag
      end

      # Framework-internal: run the key's mapped action, or `on_key`.
      def thaum_deliver_key(event)
        action = self.class.key_mapping[Chord.from_event(event)]
        on_key(event) unless action && thaum_run_action(action, event)
      end

      # Framework-internal: run the first mapped action whose class matches
      # the event, or `on_event`.
      def thaum_deliver_event(event)
        _klass, action = self.class.event_mapping.find { |klass, _| event.is_a?(klass) }
        on_event(event) unless action && thaum_run_action(action, event)
      end

      private

      # Returns true when the action handled the event, false when it relayed.
      def thaum_run_action(action, event)
        tag = Object.new
        handled = false
        frames = (Thread.current[:thaum_relay_frames] ||= [])
        frames.push([self, tag])
        begin
          catch(tag) do
            thaum_call_action(action, event)
            handled = true
          end
        ensure
          frames.pop
        end
        handled
      end

      def thaum_call_action(action, event)
        case action
        when Symbol
          method(action).arity.zero? ? send(action) : send(action, event)
        else
          action.arity.zero? ? instance_exec(&action) : instance_exec(event, &action)
        end
      end
    end
  end
end
