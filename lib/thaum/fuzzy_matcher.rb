# frozen_string_literal: true

module Thaum
  # Scores how well a query fuzzily matches a text: the query's characters
  # must all appear in the text, in order, but not necessarily together.
  # Pure Ruby with no rendering or Sigil dependencies, so any list can use it.
  #
  #   matcher = Thaum::FuzzyMatcher.new("rb")
  #   matcher.match("ruby")              # => #<data Match score=..., positions=[0, 2]>
  #   matcher.match("go")                # => nil
  #   matcher.filter(%w[go ruby rabbit]) # => Results, best first
  #
  # Matching ignores case (Unicode-aware, so "É" matches "é") and treats a
  # composed accent ("é") and a decomposed one ("e" + U+0301) as the same
  # character. Positions are indices into the text's grapheme clusters, the
  # units Canvas draws, so a combining mark, a wide CJK glyph or an emoji
  # sequence is one position however many bytes or codepoints it holds.
  #
  # Among the ways the query fits a text, the matcher takes the best one:
  # it rewards characters at the start of a word (after a space or
  # punctuation, or a camelCase hump), runs of consecutive characters and
  # characters typed in the text's own case, and penalizes gaps.
  class FuzzyMatcher
    # A text the query matched: a higher score is a better match, and
    # positions are the matched grapheme clusters' indices, ascending.
    Match = Data.define(:score, :positions)

    # One item filter kept: its index in the list given to filter, the item,
    # and its Match's score and positions.
    Result = Data.define(:index, :item, :score, :positions)

    MATCH       = 16
    FIRST_CHAR  = 10
    WORD_START  = 8
    CAMEL_HUMP  = 7
    CONSECUTIVE = 6
    EXACT_CASE  = 1
    GAP_START   = 3
    GAP_EXTEND  = 1
    private_constant :MATCH, :FIRST_CHAR, :WORD_START, :CAMEL_HUMP, :CONSECUTIVE,
                     :EXACT_CASE, :GAP_START, :GAP_EXTEND

    EMPTY_MATCH = Match.new(score: 0, positions: [].freeze)
    private_constant :EMPTY_MATCH

    attr_reader :query

    def initialize(query)
      @query = Rendering::Glyphs.utf8(query.to_s).dup.freeze
      @chars, @folded = clusters(@query)
    end

    # The best Match of the query in text, or nil when it doesn't match. An
    # empty query matches every text, with score 0 and no positions.
    def match(text)
      return EMPTY_MATCH if @chars.empty?

      chars, folded = clusters(text.to_s)
      return nil unless subsequence?(folded)

      best_alignment(chars: chars, folded: folded)
    end

    # The items whose text (the block's result, or to_s) matches, as Results
    # ordered best score first and, between equal scores, in list order. An
    # empty query keeps every item, in list order.
    def filter(items)
      results = []
      items.each_with_index do |item, index|
        found = match(block_given? ? yield(item) : item.to_s) or next
        results << Result.new(index: index, item: item, score: found.score, positions: found.positions)
      end
      results.sort_by { |r| [-r.score, r.index] }
    end

    private

    # text's grapheme clusters, and the same folded for comparison. Text in
    # another encoding is read as Canvas draws it (BINARY bytes as UTF-8). ASCII
    # without CR, the common case, is one cluster per byte and folds by
    # downcase (CRLF is a single cluster, so it takes the general path).
    def clusters(text)
      text = Rendering::Glyphs.utf8(text)
      return [text.chars, text.downcase.chars] if text.ascii_only? && !text.include?("\r")

      chars = text.each_grapheme_cluster.to_a
      [chars, chars.map { |c| fold(c) }]
    end

    def fold(cluster) = cluster.unicode_normalize(:nfc).downcase(:fold)

    # Cheap rejection before the scoring pass: a greedy left-to-right scan.
    def subsequence?(folded)
      i = 0
      folded.each do |c|
        i += 1 if c == @folded[i]
        return true if i == @folded.size
      end
      false
    end

    # Dynamic programming over (query char i, text cluster j): the best
    # score with query char i placed at j, coming either straight from j - 1
    # (a consecutive run) or from further back across a gap. The gap branch
    # keeps a running best so each row is linear in the text length.
    def best_alignment(chars:, folded:)
      rows = []
      prev = nil
      @folded.each_index do |i|
        prev = score_row(i: i, prev: prev, chars: chars, folded: folded)
        rows << prev
      end
      last = prev[:scores]
      j = last.each_index.select { |k| last[k] }.max_by { |k| [last[k], -k] }
      Match.new(score: last[j], positions: trace(rows: rows, j: j))
    end

    # One query char's row: for each text cluster j, the best score with
    # that char placed at j (nil where it can't go) and the cluster the
    # previous char sat at. Each predecessor is a [score, j] pair.
    def score_row(i:, prev:, chars:, folded:)
      scores = Array.new(folded.size)
      from   = Array.new(folded.size)
      gap    = nil
      folded.each_index do |j|
        gap = carry_gap(gap: gap, prev: prev, j: j) if prev
        next unless folded[j] == @folded[i]

        scores[j], from[j] = placement(i: i, j: j, prev: prev, gap: gap, chars: chars)
      end
      { scores: scores, from: from }
    end

    # [score, previous char's j] for query char i at j, or nil when the
    # previous char has nowhere to go.
    def placement(i:, j:, prev:, gap:, chars:)
      before = prev ? predecessor(prev: prev, gap: gap, j: j) : [0, nil]
      [before[0] + char_score(i: i, j: j, chars: chars), before[1]] if before
    end

    # The best previous-char placement at least two clusters back, as seen
    # from j: last column's best one more cluster away, or the cluster at
    # j - 2, which opens a new gap.
    def carry_gap(gap:, prev:, j:)
      decayed = [gap[0] - GAP_EXTEND, gap[1]] if gap
      opened  = [prev[:scores][j - 2] - GAP_START, j - 2] if j >= 2 && prev[:scores][j - 2]
      better(opened, decayed)
    end

    # Where the previous char sits for this one at j: right before it (a
    # run) or across the gap, whichever scores more.
    def predecessor(prev:, gap:, j:)
      run = [prev[:scores][j - 1] + CONSECUTIVE, j - 1] if j >= 1 && prev[:scores][j - 1]
      better(run, gap)
    end

    # The higher-scoring of two [score, j] pairs, either of which may be
    # nil; a wins a tie.
    def better(a, b)
      return b unless a
      return a unless b

      b[0] > a[0] ? b : a
    end

    def char_score(i:, j:, chars:)
      MATCH + bonus(chars: chars, j: j) + (chars[j] == @chars[i] ? EXACT_CASE : 0)
    end

    def trace(rows:, j:)
      positions = [j]
      rows.reverse_each.each_cons(2) do |row, _|
        j = row[:from][j]
        positions.unshift(j)
      end
      positions
    end

    def bonus(chars:, j:)
      return FIRST_CHAR if j.zero?

      before = chars[j - 1]
      return WORD_START unless word_char?(before)
      return CAMEL_HUMP if lower?(before) && upper?(chars[j])

      0
    end

    def word_char?(cluster) = cluster.match?(/\A[[:alnum:]]/)
    def lower?(cluster)     = cluster.match?(/\A[[:lower:]]/)
    def upper?(cluster)     = cluster.match?(/\A[[:upper:]]/)
  end
end
