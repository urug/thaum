# frozen_string_literal: true

$LOAD_PATH.unshift File.expand_path("../lib", __dir__)
require "thaum"
require "fileutils"

require "minitest/autorun"

module TestSupport
  # Removes a temp tree that a test may have chmod'ed unreadable. Each
  # directory is unlocked before it is read, top down, so nothing is denied
  # (a Dir.glob over the tree warns under -w on every locked directory).
  # Symlinks are never followed, so nothing outside the tree is touched.
  def self.remove_tree(root)
    unlock = lambda do |dir|
      File.chmod(0o755, dir)
      Dir.each_child(dir) do |name|
        path = File.join(dir, name)
        unlock.call(path) if File.lstat(path).directory?
      end
    end
    unlock.call(root)
    FileUtils.remove_entry(root)
  end

  # An overlay holding one Sigil (or nothing) in a width x height region at
  # (x, y); the rest of the screen is empty. Stands in wherever a test
  # needs something open on top of the App.
  class PlacedOverlay
    include Thaum::Overlay

    attr_reader :sigil

    def initialize(sigil = nil, width: :fill, height: 1, x: 0, y: 0)
      @sigil = sigil
      @place = { width:, height:, x:, y: }
    end

    def partition
      sigil = @sigil
      width, height, x, y = @place.values_at(:width, :height, :x, :y)
      vertical do
        region(height: y) { nil }
        region(height:) do
          horizontal do
            region(width: x) { nil }
            region(width:) { sigil }
            region(width: :fill) { nil }
          end
        end
        region(height: :fill) { nil }
      end
    end
  end
end
