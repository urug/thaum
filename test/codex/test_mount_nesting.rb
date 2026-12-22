# frozen_string_literal: true

require_relative "codex_fixtures"
require "support/mount_nesting"

# A page turned into view mounts from the outside in: the page's Octagram
# before everything inside it.
class TestCodexMountNesting < Minitest::Test
  include CodexFixtures
  include MountNesting

  # A plain first page, then a Section (an Octagram around a FormPanel).
  class FormBook
    include Thaum::Codex

    attr_reader :log

    page(:intro) { CodexFixtures::Label.new("intro") }
    page(:form)  { MountNesting::Section.new(:section, @log) }

    def initialize = (@log = [])
  end

  def test_a_page_turned_into_view_mounts_its_octagrams_before_their_contents
    book = FormBook.new
    run_book(book) do
      book.turn_to(page: :form)

      assert_section_mounted_outside_in(book.log, book.current_page)
    end
  end
end
