# frozen_string_literal: true

module DiscourseNpnCritiqueEngagement
  module AccountClosing
    # The places in another member's post that quote the leaving member or show a
    # picture, and the post's text without the ones that an administrator ticked.
    # Everything else stays as it is, except for the blank lines around a place
    # that was taken out.
    class Excerpts
      # kind: "quote", "photograph" (the member's own file) or "other_picture"
      # (somebody else's file, which can be an edited version of it).
      Place = Struct.new(:kind, :from, :to, :text, :sha1, keyword_init: true)

      QUOTE_MARKS = QuoteRewriter::QUOTATION_MARKS
      QUOTE_TAG = %r{\[quote(?<about>=[^\]]*)?\]|\[/quote\]}i
      ADDRESS = %r{(?:upload://|https?://|//|/)[^\s()"'<>\[\]]+}
      PICTURE =
        %r{
          \[!\[[^\]\n]*\]\([^)\n]*\)\]\([^)\n]*\)  # a picture that links somewhere
          | !?\[[^\]\n]*\]\([^)\n]*\)(?:\ \([\d.,]+\ [KMG]?B\))?  # a picture, or a file
          | <a\s[^>]*>\s*<img\s[^>]*>\s*</a>
          | <img\s[^>]*>
          | #{ADDRESS}
        }ix

      # A whole quote, without another one in it.
      INNER_QUOTE = %r{\[quote(?=[\]=\s])[^\]]*\](?:(?!\[/?quote[\]=\s]).)*\[/quote\]}im

      # [[topic id, post number], name, username] of what stands after "[quote",
      # with zeros or nil for what isn't there.
      def self.source_of_quote(about)
        about = about.to_s.delete_prefix("=").strip.gsub(/\A#{QUOTE_MARKS}|#{QUOTE_MARKS}\z/, "")
        parts = about.split(",").map { |part| part.strip.unicode_normalize.downcase }
        params = parts.drop(1).filter_map { |part| part.split(":", 2) if part.include?(":") }.to_h
        [[params["topic"].to_i, params["post"].to_i], parts.first, params["username"]&.strip]
      end

      # The file behind an address, if it's one of the forum's.
      def self.sha1_of(address)
        Upload.sha1_from_long_url(address) || Upload.sha1_from_short_path(address) ||
          (Upload.sha1_from_short_url(address) if address.start_with?("upload://"))
      end

      def self.sha1s_in(text)
        text.scan(ADDRESS).filter_map { |address| sha1_of(address) }.uniq
      end

      # The text without what it quotes. A quote that is never closed stays, because
      # nobody can tell where it ends.
      def self.without_quotes(text)
        loop do
          shorter = text.gsub(INNER_QUOTE, " ")
          return text if shorter == text
          text = shorter
        end
      end

      # usernames: the names this member had. post_addresses: [[topic id, post
      # number]] of their posts. photographs and pictures: the sha1 of
      # each file.
      def initialize(raw, usernames:, post_addresses: Set.new, photographs: [], pictures: [])
        @raw = raw
        @usernames = usernames.map { |name| name.unicode_normalize.downcase }
        @post_addresses = post_addresses
        @files = {}
        pictures.each { |sha1| @files[sha1] = "other_picture" }
        photographs.each { |sha1| @files[sha1] = "photograph" }
      end

      def places
        @places ||=
          begin
            quotes = quoted_places
            pictures =
              picture_places.reject do |picture|
                quotes.any? { |quote| picture.from >= quote.from && picture.to <= quote.to }
              end
            (quotes + pictures).sort_by(&:from)
          end
      end

      # The text without the places at these positions in `places`.
      def without(indexes)
        taken = places.values_at(*indexes.uniq.sort).compact
        return @raw if taken.empty?

        text = +""
        position = 0
        taken.each do |place|
          text << @raw[position...place.from]
          position = place.to
          # What stood on lines of its own leaves one blank line, not two gaps.
          rest = @raw[position..]
          if text.match?(/(?:\A|\n)[ \t]*\z/) && rest.match?(/\A[ \t]*(?:\n|\z)/)
            text = text.rstrip
            position += rest[/\A\s*/].length
            text << "\n\n" if text.present? && position < @raw.length
          end
        end
        text << @raw[position..]
        text = text.gsub(%r{\[grid[^\]\n]*\]\s*\[/grid\]}i, "")
        # As Discourse saves it.
        text = TextCleaner.normalize_whitespaces(text).rstrip
        return text if text.present?

        key = taken.all? { |place| place.kind == "quote" } ? "quote_removed" : "photograph_removed"
        I18n.with_locale(SiteSetting.default_locale) do
          I18n.t("npn_critique_engagement.account_closing.#{key}")
        end
      end

      private

      # Quotes can be inside each other, so this pairs each tag with its end.
      def quoted_places
        open = []
        found = []
        @raw.scan(QUOTE_TAG) do
          match = Regexp.last_match
          if match[0].start_with?("[/")
            from, theirs = open.pop
            next if from.nil? || !theirs
            found << Place.new(
              kind: "quote",
              from: from,
              to: match.end(0),
              text: @raw[from...match.end(0)],
            )
          else
            open << [match.begin(0), quotes_member?(match[:about])]
          end
        end
        # A quote within a quote that goes anyway is the same place.
        found.reject do |place|
          found.any? do |other|
            !other.equal?(place) && other.from <= place.from && other.to >= place.to
          end
        end
      end

      def quotes_member?(about)
        return false if about.blank?

        address, name, username = self.class.source_of_quote(about)
        return true if @post_addresses.include?(address)
        # With a display name in front, the username is a parameter of its own.
        @usernames.include?(username || name)
      end

      def picture_places
        return [] if @files.empty?

        found = []
        @raw.scan(PICTURE) do
          match = Regexp.last_match
          sha1 = file_in(match[0])
          next if sha1.nil?
          found << Place.new(
            kind: @files[sha1],
            from: match.begin(0),
            to: match.end(0),
            text: match[0],
            sha1: sha1,
          )
        end
        found
      end

      def file_in(text)
        files = self.class.sha1s_in(text).select { |sha1| @files.key?(sha1) }
        # One that shows both is there because of the member's own photograph.
        files.find { |sha1| @files[sha1] == "photograph" } || files.first
      end
    end
  end
end
