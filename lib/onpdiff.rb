# frozen_string_literal: true

# Use "An O(NP) Sequence Comparison Algorithm" as described by Sun Wu, Udi Manber and Gene Myers
# in https://publications.mpi-cbg.de/Wu_1990_6334.pdf

class ONPDiff
  class DiffLimitExceeded < StandardError
    attr_reader :comparisons_used, :comparison_budget, :left_size, :right_size

    def initialize(comparisons_used:, comparison_budget:, left_size:, right_size:)
      @comparisons_used = comparisons_used
      @comparison_budget = comparison_budget
      @left_size = left_size
      @right_size = right_size
      super(
        "Diff comparison budget exceeded (used=#{comparisons_used}, budget=#{comparison_budget}, left_size=#{left_size}, right_size=#{right_size})",
      )
    end
  end

  DEFAULT_COMPARISON_BUDGET_FACTOR = 200
  MAX_COMPARISON_BUDGET = 2_000_000

  attr_reader :comparison_budget, :comparisons_used

  def initialize(
    a,
    b,
    comparison_budget_factor: DEFAULT_COMPARISON_BUDGET_FACTOR,
    max_comparison_budget: MAX_COMPARISON_BUDGET
  )
    @a, @b = a, b
    @m, @n = a.size, b.size
    if @reverse = @m > @n
      @a, @b = @b, @a
      @m, @n = @n, @m
    end
    @is_string = @a.is_a?(String) && @b.is_a?(String)
    if @is_string
      if @a.valid_encoding? && @b.valid_encoding?
        @eq_a = @a.ascii_only? ? @a.bytes : @a.codepoints
        @eq_b = @b.ascii_only? ? @b.bytes : @b.codepoints
      else
        @eq_a = @a.chars
        @eq_b = @b.chars
      end
    else
      intern = {}
      next_id = 0
      @eq_a = @a.map { |el| intern[el] ||= (next_id += 1) }
      @eq_b = @b.map { |el| intern[el] ||= (next_id += 1) }
    end
    @offset = @m + 1
    @delta = @n - @m
    @comparison_budget = [comparison_budget_factor * (@m + @n), max_comparison_budget].min
    @comparisons_used = 0
  end

  def diff
    @diff ||= build_edit_script(compose)
  end

  def short_diff
    @short_diff ||= build_short_edit_script(compose)
  end

  def paragraph_diff
    @paragraph_diff ||= build_paragraph_edit_script(diff)
  end

  private

  def compose
    return @shortest_path if @shortest_path

    m = @m
    n = @n
    offset = @offset
    delta = @delta
    eq_a = @eq_a
    eq_b = @eq_b
    budget = @comparison_budget
    used = @comparisons_used

    size = m + n + 3
    fp = Array.new(size, -1)
    path = Array.new(size, -1)
    bt_x = []
    bt_y = []
    bt_prev = []

    p = -1
    delta_offset = delta + offset

    until fp[delta_offset] == n
      p += 1

      k = -p
      while k < delta
        k_off = k + offset
        left_p = fp[k_off - 1] + 1
        right_pp = fp[k_off + 1]
        if left_p > right_pp
          r = path[k_off - 1]
          y = left_p
        else
          r = path[k_off + 1]
          y = right_pp
        end
        x = y - k
        while x < m && y < n
          used += 1
          if used > budget
            @comparisons_used = used
            raise_diff_limit_exceeded!
          end
          break if eq_a[x] != eq_b[y]
          x += 1
          y += 1
        end
        idx = bt_x.size
        path[k_off] = idx
        bt_x << x
        bt_y << y
        bt_prev << r
        fp[k_off] = y
        k += 1
      end

      k = delta + p
      while k > delta
        k_off = k + offset
        left_p = fp[k_off - 1] + 1
        right_pp = fp[k_off + 1]
        if left_p > right_pp
          r = path[k_off - 1]
          y = left_p
        else
          r = path[k_off + 1]
          y = right_pp
        end
        x = y - k
        while x < m && y < n
          used += 1
          if used > budget
            @comparisons_used = used
            raise_diff_limit_exceeded!
          end
          break if eq_a[x] != eq_b[y]
          x += 1
          y += 1
        end
        idx = bt_x.size
        path[k_off] = idx
        bt_x << x
        bt_y << y
        bt_prev << r
        fp[k_off] = y
        k -= 1
      end

      left_p = fp[delta_offset - 1] + 1
      right_pp = fp[delta_offset + 1]
      if left_p > right_pp
        r = path[delta_offset - 1]
        y = left_p
      else
        r = path[delta_offset + 1]
        y = right_pp
      end
      x = y - delta
      while x < m && y < n
        used += 1
        if used > budget
          @comparisons_used = used
          raise_diff_limit_exceeded!
        end
        break if eq_a[x] != eq_b[y]
        x += 1
        y += 1
      end
      idx = bt_x.size
      path[delta_offset] = idx
      bt_x << x
      bt_y << y
      bt_prev << r
      fp[delta_offset] = y
    end

    @comparisons_used = used

    r = path[delta_offset]
    shortest_path = []
    while r != -1
      shortest_path << [bt_x[r], bt_y[r]]
      r = bt_prev[r]
    end
    @shortest_path = shortest_path
  end

  def build_edit_script(shortest_path)
    ses = []
    px, py = 0, 0
    seq_a = @is_string && !@a.ascii_only? ? @a.chars : @a
    seq_b = @is_string && !@b.ascii_only? ? @b.chars : @b
    add_op = @reverse ? :delete : :add
    del_op = @reverse ? :add : :delete

    i = shortest_path.size - 1
    while i >= 0
      sx, sy = shortest_path[i]
      s_diff = sy - sx
      while px < sx || py < sy
        if s_diff > py - px
          ses << [seq_b[py], add_op]
          py += 1
        elsif s_diff < py - px
          ses << [seq_a[px], del_op]
          px += 1
        else
          ses << [seq_a[px], :common]
          px += 1
          py += 1
        end
      end
      i -= 1
    end
    ses
  end

  def build_short_edit_script(shortest_path)
    return build_short_string_edit_script(shortest_path) if @is_string

    ses = []
    px, py = 0, 0
    add_op = @reverse ? :delete : :add
    del_op = @reverse ? :add : :delete

    i = shortest_path.size - 1
    while i >= 0
      sx, sy = shortest_path[i]
      s_diff = sy - sx
      while px < sx || py < sy
        if s_diff > py - px
          if ses.size > 0 && ses[-1][1] == add_op
            ses[-1][0] << @b[py]
          else
            ses << [@b[py], add_op]
          end
          py += 1
        elsif s_diff < py - px
          if ses.size > 0 && ses[-1][1] == del_op
            ses[-1][0] << @a[px]
          else
            ses << [@a[px], del_op]
          end
          px += 1
        else
          if ses.size > 0 && ses[-1][1] == :common
            ses[-1][0] << @a[px]
          else
            ses << [@a[px], :common]
          end
          px += 1
          py += 1
        end
      end
      i -= 1
    end
    ses
  end

  def build_short_string_edit_script(shortest_path)
    ses = []
    px, py = 0, 0
    add_op = @reverse ? :delete : :add
    del_op = @reverse ? :add : :delete

    i = shortest_path.size - 1
    while i >= 0
      sx, sy = shortest_path[i]
      s_diff = sy - sx
      while px < sx || py < sy
        cur_diff = py - px
        if s_diff > cur_diff
          py_end = py + (s_diff - cur_diff)
          py_end = sy if py_end > sy
          chunk = @b[py...py_end]
          if !ses.empty? && ses[-1][1] == add_op
            ses[-1][0] << chunk
          else
            ses << [+chunk, add_op]
          end
          py = py_end
        elsif s_diff < cur_diff
          px_end = px + (cur_diff - s_diff)
          px_end = sx if px_end > sx
          chunk = @a[px...px_end]
          if !ses.empty? && ses[-1][1] == del_op
            ses[-1][0] << chunk
          else
            ses << [+chunk, del_op]
          end
          px = px_end
        else
          rem_x = sx - px
          rem_y = sy - py
          count = rem_x < rem_y ? rem_x : rem_y
          chunk = @a[px, count]
          if !ses.empty? && ses[-1][1] == :common
            ses[-1][0] << chunk
          else
            ses << [+chunk, :common]
          end
          px += count
          py += count
        end
      end
      i -= 1
    end
    ses
  end

  # A modified paragraph shows up in the edit script as a delete run next to
  # an add run. Pairing those runs positionally mis-pairs whenever the run
  # lengths differ (e.g. a split or merged paragraph), word-diffing unrelated
  # blocks. Pair them by content instead: an order-preserving alignment picks
  # the most similar candidates and anything below the threshold stays a
  # whole delete/insert. Matched paragraphs are emitted as
  # [[before_block, after_block], :mod] so consumers word-diff exactly those.
  PARAGRAPH_PAIRING_THRESHOLD = 0.2
  MAX_PARAGRAPH_PAIRING_CELLS = 400

  def build_paragraph_edit_script(ses)
    paragraph_ses = []
    i = 0
    while i < ses.size
      op_code = ses[i][1]
      if op_code == :common
        paragraph_ses << ses[i]
        i += 1
        next
      end

      j = i
      j += 1 while j < ses.size && ses[j][1] == op_code
      opposite_op_code = op_code == :add ? :delete : :add
      k = j
      k += 1 while k < ses.size && ses[k][1] == opposite_op_code

      first_run = ses[i...j]
      second_run = ses[j...k]
      dels, adds = op_code == :delete ? [first_run, second_run] : [second_run, first_run]
      paragraph_ses.concat(pair_paragraph_runs(dels, adds))
      i = k
    end

    paragraph_ses
  end

  def pair_paragraph_runs(dels, adds)
    return dels + adds if dels.empty? || adds.empty?
    # A single delete facing a single add can only pair with each other, and
    # word-diffing them is friendlier than two highlighted whole paragraphs.
    return [[[dels[0][0], adds[0][0]], :mod]] if dels.size == 1 && adds.size == 1

    out = []
    di = 0
    ai = 0
    align_paragraphs(dels, adds).each do |(dm, am)|
      out.concat(dels[di...dm])
      out.concat(adds[ai...am])
      out << [[dels[dm][0], adds[am][0]], :mod]
      di = dm + 1
      ai = am + 1
    end
    out.concat(dels[di..]) if di < dels.size
    out.concat(adds[ai..]) if ai < adds.size
    out
  end

  # Needleman-Wunsch style order-preserving maximum similarity matching over
  # the two runs. Returns matched [delete_index, add_index] pairs.
  def align_paragraphs(dels, adds)
    m = dels.size
    n = adds.size
    return positional_paragraph_matches(m, n) if m * n > MAX_PARAGRAPH_PAIRING_CELLS

    left = dels.map { |el, _| paragraph_wordset(el) }
    right = adds.map { |el, _| paragraph_wordset(el) }
    dp = Array.new(m + 1) { Array.new(n + 1, 0.0) }
    (1..m).each do |x|
      (1..n).each do |y|
        score = paragraph_similarity(left[x - 1], right[y - 1])
        score = 0.0 if score < PARAGRAPH_PAIRING_THRESHOLD
        dp[x][y] = [dp[x - 1][y], dp[x][y - 1], dp[x - 1][y - 1] + score].max
      end
    end

    # Walking back from the end, skip before matching on ties so a paragraph
    # that is equally similar to several candidates pairs with the earliest.
    matches = []
    x = m
    y = n
    while x > 0 && y > 0
      if dp[x][y] == dp[x][y - 1]
        y -= 1
      elsif dp[x][y] == dp[x - 1][y]
        x -= 1
      else
        matches << [x - 1, y - 1]
        x -= 1
        y -= 1
      end
    end
    matches.reverse
  end

  # Fallback for absurdly large runs: pair from the front without any content
  # check, still emitting every paragraph exactly once.
  def positional_paragraph_matches(m, n)
    Array.new([m, n].min) { |t| [t, t] }
  end

  # Scripts written without spaces between words would otherwise scan as one
  # token per sentence, so any edit drops the similarity to zero. Character
  # bigrams stand in for words there.
  UNSPACED_SCRIPT = /[\p{Han}\p{Hiragana}\p{Katakana}\p{Thai}\p{Lao}\p{Khmer}\p{Myanmar}]+/
  PARAGRAPH_TOKEN = /#{UNSPACED_SCRIPT}|\p{Alnum}+/
  private_constant :UNSPACED_SCRIPT, :PARAGRAPH_TOKEN

  def paragraph_wordset(html)
    tokens = html.to_s.gsub(/<[^>]*>/, " ").downcase.scan(PARAGRAPH_TOKEN)
    tokens
      .flat_map do |token|
        if token.size > 1 && UNSPACED_SCRIPT.match?(token[0])
          token.chars.each_cons(2).map(&:join)
        else
          token
        end
      end
      .uniq
  end

  def paragraph_similarity(a, b)
    return 0.0 if a.empty? || b.empty?
    intersection = (a & b).size
    union = a.size + b.size - intersection
    return 0.0 if union.zero?
    intersection.to_f / union
  end

  def raise_diff_limit_exceeded!
    raise DiffLimitExceeded.new(
            comparisons_used: @comparisons_used,
            comparison_budget: @comparison_budget,
            left_size: @m,
            right_size: @n,
          )
  end
end
