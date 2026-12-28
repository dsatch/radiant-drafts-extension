module RadiantDrafts
  # Two texts as one list of runs, each :same, :gone, :added or :skipped. Lines
  # are compared first, then the words of the lines that changed.
  module Differences
    WORDS = /\s+|<[^<>]*>|[[:word:]'’]+|[^\s[:word:]]/
    AROUND = 2 # unchanged lines to show beside a change
    MOST_WORDS = 3000 # comparing more than this takes too long

    module_function

    def between(old, new)
      runs = []
      hunks(old.to_s.lines, new.to_s.lines).each do |gone, added, same|
        same ? runs << [:same, same] : words(gone.join, added.join).each { runs << _1 }
      end
      join(shorten(runs))
    end

    # Neighbours of one kind as one.
    def join(runs)
      runs.chunk_while { |a, b| a.first == b.first && a.first != :skipped }.map { |same| same.size == 1 ? same.first : [same.first.first, same.map(&:last).join] }
    end

    # Lines in groups: [[], [], same lines], or [gone, added, nil].
    def hunks(old, new)
      groups = []
      Diff::LCS.sdiff(old, new).each do |step|
        if step.unchanged?
          groups << [[], [], []] unless groups.last&.last
          groups.last.last << step.old_element
        else
          groups << [[], [], nil] if groups.empty? || groups.last.last
          groups.last[0] << step.old_element if step.old_element
          groups.last[1] << step.new_element if step.new_element
        end
      end
      groups
    end

    def words(old, new)
      a, b = old.scan(WORDS), new.scan(WORDS)
      return whole(old, new) if a.size > MOST_WORDS || b.size > MOST_WORDS

      runs, gone, added = [], +"", +""
      finish = -> { runs.concat(whole(gone, added)); gone, added = +"", +"" }
      steps = Diff::LCS.sdiff(a, b)
      steps.each_with_index do |step, i|
        # A space between two changed words reads better as part of the change.
        between = step.unchanged? && step.old_element.match?(/\A[^\S\n]+\z/) && (gone + added).present? && steps[i + 1] && !steps[i + 1].unchanged?
        if step.unchanged? && !between
          finish.call
          runs.last&.first == :same ? runs.last[1] << step.old_element : runs << [:same, +step.old_element]
        else
          gone << step.old_element.to_s
          added << step.new_element.to_s
        end
      end
      finish.call
      runs
    end

    def whole(old, new) = [[:gone, old], [:added, new]].reject { _1.last.empty? }

    def shorten(runs)
      runs.each_with_index.flat_map do |(kind, text), i|
        next [[kind, text]] unless text.is_a?(Array)

        first = i.zero? ? 0 : AROUND
        last = i == runs.size - 1 ? 0 : AROUND
        next [[:same, text.join]] if text.size <= first + last + 2

        [[:same, text.first(first).join], [:skipped, text.size - first - last], [:same, text.last(last).join]].reject { _1.last == "" }
      end
    end
  end
end
