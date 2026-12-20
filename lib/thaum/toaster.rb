# frozen_string_literal: true

module Thaum
  # Framework-internal: the App's toaster, opened at startup as the one
  # always-on-top root (Concerns::OverlayStack#thaum_open_top_root). App
  # code never summons or ends it, and it never takes the keyboard. Until
  # it holds toasts it places nothing, and the whole screen is a press:
  # :pass backdrop, so the App and the overlays below work as if it were
  # not there.
  class Toaster
    include Overlay

    def partition = vertical { backdrop(height: :fill, press: :pass) }
  end
end
