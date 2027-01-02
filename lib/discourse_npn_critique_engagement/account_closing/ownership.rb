# frozen_string_literal: true

module DiscourseNpnCritiqueEngagement
  module AccountClosing
    # Whether everything in a place is the leaving member's, so that one press may
    # tick it. A place goes whole, and people sometimes write inside a quote or link
    # a picture of their own to the member's. In doubt the answer is no, and an
    # administrator looks at the place. Only reads.
    class Ownership
      # An emoji counts as a word. Punctuation doesn't, because Discourse changes it
      # when somebody quotes a part of a post.
      WORD = /[\p{L}\p{N}][\p{L}\p{M}\p{N}]*|\p{So}/
      # These can differ between a post and a quote of it too: the description and
      # size of a picture, the frame around several, and the numbers of a list. The
      # description is usually the name of the file.
      LAYOUT = %r{!\[[^\]\n]*\](?=\()|\[/?grid(?:\s+mode=\w+)?\]|^[ \t]*\d+[.)][ \t]+(?=\S)}i
      # Also with attributes, like [quote author="name"].
      QUOTE_TAG = %r{\[quote(?<about>=[^\]]*)?\]|\[quote\s[^\]]*\]|\[/quote\]}i
      # As Discourse writes them. Somebody can write inside a tag too.
      PLAIN_TAG =
        %r{
          \A\[(?:
            /?quote
            | quote=[^\],\n]+
              (?:,[ ]*(?:(?:post|topic):[ ]*\d+|full:[ ]*true|username:[^\s,\]]+))*
              #{Excerpts::QUOTE_MARKS}?
          )\]\z
        }ix
      CITED_LINE = /^[ \t]*>.*$/

      def initialize(inventory, places)
        @inventory = inventory
        @places = places
      end

      def only_theirs?(place)
        case place.kind
        when "quote"
          files_are_theirs?(Excerpts.sha1s_in(place.text)) && words_are_theirs?(place.text)
        when "photograph"
          picture_is_theirs?(place.text)
        else
          place.kind != "other_picture"
        end
      end

      private

      def files_are_theirs?(sha1s)
        sha1s.all? { |sha1| their_files.include?(sha1) }
      end

      # Every piece of the quote has to be in the post that it says it's from, in one
      # go and word for word, as the post is now or as it was earlier.
      def words_are_theirs?(quote)
        return false if quote.gsub(QUOTE_TAG).any? { |tag| !tag.match?(PLAIN_TAG) }

        pieces(quote).all? do |address, piece|
          words = words(piece)
          words.blank? || their_texts.fetch(address, []).any? { |text| text.include?(words) }
        end
      end

      # Nothing but their files: no other address, and no words that somebody made a
      # link of or put in a title.
      def picture_is_theirs?(text)
        text = text.gsub(LAYOUT, "").gsub(%r{</a>}i, "")
        addresses = text.scan(Excerpts::ADDRESS)
        return false if !files_are_theirs?(addresses.map { |address| Excerpts.sha1_of(address) })

        rest =
          text
            .gsub(/<(?:(?!title=)[^>])*>|\[[^\]\n]*\.\w+\\?\|attachment\]/i, "")
            .gsub(Excerpts::ADDRESS, "")
            .gsub(/\([\d.,]+ [KMG]?B\)/, "")
        words(rest).blank?
      end

      # [[address of the quote that it's in, or nil, text]], in order, without the tags.
      def pieces(text)
        open = []
        found = []
        position = 0
        text.scan(QUOTE_TAG) do
          match = Regexp.last_match
          found << [open.last, text[position...match.begin(0)]]
          if match[0].start_with?("[/")
            open.pop
          else
            open << Excerpts.source_of_quote(match[:about]).first
          end
          position = match.end(0)
        end
        found << [open.last, text[position..]]
      end

      # " word word word ", so that a part of it only fits at the ends of words.
      def words(text)
        text =
          text
            .gsub(LAYOUT, "")
            .gsub(Excerpts::ADDRESS) { |address| Excerpts.sha1_of(address) || address }
            .gsub(smileys) { |smiley| ":#{Emoji.translations[smiley]}:" }
        found = Emoji.gsub_emoji_to_unicode(text).unicode_normalize(:nfkc).downcase.scan(WORD)
        found.empty? ? "" : " #{found.join(" ")} "
      end

      # Discourse makes emoji of them, and a quote has the emoji's name.
      def smileys
        @smileys ||=
          /(?<!\S)#{Regexp.union(Emoji.translations.keys.sort_by { |k| -k.length })}(?!\w)/
      end

      def their_files
        @their_files ||=
          Upload
            .where(
              user_id: @inventory.user.id,
              sha1: @places.flat_map { |place| Excerpts.sha1s_in(place.text) }.uniq,
            )
            .pluck(:sha1)
            .to_set
      end

      # {address => [words of each version]} of the member's posts that are quoted.
      # Not of those that other people wrote in, and without what they quote or cite
      # in turn.
      def their_texts
        @their_texts ||=
          begin
            quotes = @places.select { |place| place.kind == "quote" }
            wanted = quotes.flat_map { |place| pieces(place.text).map(&:first) }.compact.to_set
            posts =
              Post
                .with_deleted
                .where(id: @inventory.post_ids, topic_id: wanted.map(&:first).uniq)
                .where.not(id: @inventory.shared_post_ids)
                .pluck(:id, :topic_id, :post_number, :raw)
                .select { |_, *address, _| wanted.include?(address) }
            earlier =
              PostRevision
                .where(post_id: posts.map(&:first))
                .pluck(:post_id, :modifications)
                .group_by(&:first)
            posts.to_h do |id, *address, raw|
              versions = earlier.fetch(id, []).flat_map { |_, changes| Array(changes["raw"]) }
              own =
                [raw, *versions].compact.uniq.flat_map do |text|
                  pieces(text).flat_map { |quoted, piece| quoted ? [] : piece.split(CITED_LINE) }
                end
              [address, own.map { |piece| words(piece) }.uniq]
            end
          end
      end
    end
  end
end
