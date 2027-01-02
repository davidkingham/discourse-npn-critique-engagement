# frozen_string_literal: true

require_relative "../../support/account_closing_helpers"

# Through the page, which marks what may be somebody else's. One press leaves that out.
describe DiscourseNpnCritiqueEngagement::AccountClosing::Ownership do
  include AccountClosingHelpers

  fab!(:admin)
  fab!(:member) { Fabricate(:user, username: "Leaving_Member", refresh_auto_groups: true) }
  fab!(:critic) { Fabricate(:user, username: "critic", refresh_auto_groups: true) }

  let(:photograph) { image(member, "blue") }
  let(:own) { image(critic, "green") }
  let(:long_address) { "/uploads/default/original/1X/#{photograph.sha1}.png" }
  let(:text) { <<~MD.strip }
      I got up at **four** for this. "Worth it?" I don't know... 🙂 Thanks :)

      - f/8, 1/60
      - [the place](https://example.com/marsh)

      1. Is the sky too bright?
      1. Does the crop work?

      ![frost|690x460](#{photograph.short_url})

      An old sentence. Nobody else was there.
    MD
  let!(:thread) do
    start_thread(member, "Frost on the marsh grass", text).tap { show(photograph, _1.first_post) }
  end

  before { SiteSetting.npn_critique_engagement_enabled = true }

  def quote(body, post: thread.first_post, name: "Leaving_Member")
    "[quote=\"#{name}, post:#{post.post_number}, topic:#{post.topic_id}\"]\n#{body}\n[/quote]"
  end

  def places(raw, files: [])
    post = write(critic, thread, "#{raw}\n\nA critique.")
    show(files, post)
    preview_of(member)[:others_posts].find { |entry| entry[:id] == post.id }[:places]
  end

  def expect_mixed(raw, **)
    expect(places(raw, **).sole[:mixed]).to eq(true), raw
  end

  def expect_theirs(raw, **)
    expect(places(raw, **).sole).not_to include(:mixed), raw
  end

  describe "a quote" do
    it "is the member's when all of it is in their post" do
      expect_theirs(quote(text))
      expect_theirs(quote("got up at four for"))
      expect_theirs(quote("“Worth it?” I don’t know… :slight_smile: Thanks :slight_smile:"))
      expect_theirs(quote("1. Is the sky too bright?\n2. Does the crop work?"))
      expect_theirs(quote("* f/8, 1/60\n* [the place](https://example.com/marsh)"))
      expect_theirs(quote("![frost.jpg|345x230, 50%](#{photograph.short_url})"))
      expect_theirs(quote("[grid]\n![frost](#{long_address})\n[/grid]\n\nAn old sentence."))
    end

    it "is the member's when they have changed the words since" do
      thread.first_post.revise(
        member,
        { raw: text.sub("An old sentence.", "A new sentence.") },
        force_new_version: true,
      )

      expect_theirs(quote("An old sentence."))
      expect_theirs(quote("A new sentence."))
    end

    it "is the member's with a quote of their own in it" do
      reply = write(member, thread, "#{quote("An old sentence.")}\n\nAs I said.")

      expect_theirs(quote(reply.raw, post: reply))
    end

    it "may be somebody else's with other words in it" do
      expect_mixed(quote("An old sentence.\n\nI like the light."))
      expect_mixed(quote("I like the light.\n\nAn old sentence."))
      expect_mixed(quote("An old sentence. No."))
      expect_mixed(quote("An old sentence.\n\nI don't know"))
      expect_mixed(quote("An old sentence.\n\n👍"))
      expect_mixed(quote("An old sentence.\n\n:+1:"))
      expect_mixed(quote("An old sentence.\n\n:("))
      expect_mixed(quote("An old sentence.\n\n![I like the light]"))
      expect_mixed(quote("An old sentence.\n\nhttps://example.com/mine"))
    end

    it "may be somebody else's with another picture in it" do
      expect_mixed(quote("An old sentence.\n\n![a|1x1](#{own.short_url})"), files: [own])
      expect_mixed(quote("An old sentence.\n\n![](https://example.com/mine.jpg)"))
      expect_mixed(quote("An old sentence.\n\n<img src=\"#{own.url}\">"), files: [own])
    end

    it "may be somebody else's when the member's post shows that person's picture" do
      reply = write(member, thread, "Yours:\n\n![a|1x1](#{own.short_url})")
      show(own, reply)

      expect_mixed(quote(reply.raw, post: reply), files: [own])
    end

    it "may be somebody else's with a quote of another member in it" do
      critique = write(critic, thread, "I like the light.")
      inner = quote("I like the light.", post: critique, name: "critic")
      reply = write(member, thread, "#{inner}\n\nThank you.")

      expect_mixed(quote(reply.raw, post: reply))
      expect_mixed(quote("I like the light.", post: reply))
      expect_theirs(quote("Thank you.", post: reply))
    end

    it "may be somebody else's when the member cites that person" do
      reply = write(member, thread, "> I like the light.\n\nThank you.")

      expect_mixed(quote(reply.raw, post: reply))
      expect_theirs(quote("Thank you.", post: reply))
    end

    it "may be somebody else's with words inside its tags" do
      about = "post:1, topic:#{thread.id}"

      expect_mixed("[quote=\"Leaving_Member, #{about}, I like it\"]\nAn old sentence.\n[/quote]")
      expect_mixed("[quote=\"Leaving_Member, #{about}\nI like it]\nAn old sentence.\n[/quote]")
      expect_theirs(
        "[quote=\"A Name, #{about}, full:true, username:Leaving_Member\"]\nAn old sentence.\n[/quote]",
      )
    end

    it "may be somebody else's when there's no post of the member's to compare it with" do
      critique = write(critic, thread, "An old sentence.")

      expect_mixed("[quote=\"Leaving_Member\"]\nAn old sentence.\n[/quote]")
      expect_mixed(quote("An old sentence.", post: critique))
    end

    it "may be somebody else's when other people wrote in the member's post" do
      given = give(write(critic, thread, "Written by somebody else"), member)
      wiki = write(member, thread, "A list for all of us")
      wiki.revise(critic, { raw: "A list for all of us, with my place" }, force_new_version: true)

      expect_mixed(quote("Written by somebody else", post: given, name: "critic"))
      expect_mixed(quote("with my place", post: wiki))
    end
  end

  describe "a photograph" do
    let(:short) { photograph.short_url }

    def expect_only_the_picture(raw)
      place = places(raw, files: [photograph]).sole
      expect(place).to include(kind: "photograph", images: [be_present])
      expect(place).not_to include(:mixed), raw
    end

    it "is the member's in the ways that a post can show it" do
      expect_only_the_picture("![frost|690x460](#{short})")
      expect_only_the_picture("[![frost f/8|690x460](#{short})](#{long_address})")
      expect_only_the_picture("[frost.png|attachment](#{short}) (1.2 MB)")
      expect_only_the_picture("<a href=\"#{long_address}\"><img src=\"#{short}\" /></a>")
      expect_only_the_picture("#{Discourse.base_url}#{long_address}")
    end

    it "may have somebody else's picture or words with it" do
      expect_mixed("[![a|1x1](#{own.short_url})](#{short})", files: [photograph, own])
      expect_mixed("[![a|1x1](https://example.com/mine.jpg)](#{short})", files: [photograph])
      expect_mixed("[the first version, with warmer light](#{short})", files: [photograph])
      expect_mixed("[with warmer light|attachment](#{short})", files: [photograph])
      expect_mixed("![a|1x1](#{short} \"I like the light\")", files: [photograph])
    end

    it "shows every picture and the text when there's more to it" do
      place = places("[![a|1x1](#{own.short_url})](#{short})", files: [photograph, own]).sole

      expect(place[:images]).to contain_exactly(
        end_with(File.basename(own.url)),
        end_with(File.basename(photograph.url)),
      )
      expect(place[:text]).to include(own.short_url)
    end
  end

  it "says nothing about a picture that somebody else uploaded, or about earlier versions" do
    expect(places("![a|1x1](#{own.short_url})", files: [own]).sole).to include(
      kind: "other_picture",
      images: [be_present],
    )

    edited = write(critic, thread, "#{quote("An old sentence.")}\n\nA critique.")
    edited.revise(critic, { raw: "A critique." }, force_new_version: true)
    entry = preview_of(member)[:others_posts].find { |post| post[:id] == edited.id }
    expect(entry[:places].sole).to include(kind: "old_version")
    expect(entry[:places].sole).not_to include(:mixed)
  end
end
