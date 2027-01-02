# frozen_string_literal: true

require_relative "../../support/account_closing_helpers"

describe DiscourseNpnCritiqueEngagement::AccountClosing::Preview do
  include AccountClosingHelpers

  fab!(:admin)
  fab!(:member) { Fabricate(:user, username: "Leaving_Member", refresh_auto_groups: true) }
  fab!(:critic) { Fabricate(:user, username: "critic", refresh_auto_groups: true) }

  let!(:thread) { start_thread(member, "Frost on the marsh grass", "My photograph") }

  before { SiteSetting.npn_critique_engagement_enabled = true }

  def quote(body, name: "critic", post: 2)
    "[quote=\"#{name}, post:#{post}, topic:#{thread.id}\"]\n#{body}\n[/quote]"
  end

  describe "videos" do
    # As discourse-npn-vimeo-upload does it.
    def note_upload(number, user_id)
      PluginStore.set(
        "discourse-npn-vimeo-upload",
        "video:#{number}",
        { "user_id" => user_id, "created_at" => Time.zone.now.iso8601 },
      )
    end

    def videos
      preview_of(member)[:videos].map { |video| [video[:url], video[:certain]] }
    end

    it "are certain when the member uploaded them with NPN's button" do
      note_upload(41, member.id)
      note_upload(42, member.id)
      write(member, thread, "https://vimeo.com/41")
      write(member, thread, "Another one:\n\nhttps://vimeo.com/42/abc123def")

      expect(videos).to contain_exactly(
        ["https://vimeo.com/41", true],
        ["https://vimeo.com/42/abc123def", true],
      )
    end

    it "need a look when nothing says who uploaded them" do
      note_upload(41, critic.id)
      note_upload(43, critic.id + 1_000_000)
      addresses = %w[
        https://vimeo.com/4
        https://vimeo.com/410
        https://vimeo.com/43
        https://vimeo.com/showcase/41
        https://vimeo.com/somebody
      ]
      write(member, thread, addresses.join("\n\n"))

      expect(videos).to match_array(addresses.map { |address| [address, false] })
    end

    it "aren't listed when somebody else uploaded them" do
      note_upload(41, critic.id)
      [
        "https://vimeo.com/41",
        "https://vimeo.com/41/abc123def?share=copy",
        "https://player.vimeo.com/video/41?h=abc123def",
        "https://vimeo.com/manage/videos/41",
        "https://vimeo.com/channels/birds/41",
        "https://vimeo.com/groups/birds/videos/41",
        "Your video, https://vimeo.com/41.",
        "[your video](https://www.vimeo.com/41)",
        "> https://vimeo.com/41",
        quote("https://vimeo.com/41"),
      ].each { |raw| write(member, thread, "#{raw}\n\nThank you!") }

      expect(videos).to eq([])
    end

    it "aren't listed when the member only quotes them" do
      note_upload(41, member.id)
      write(member, thread, "#{quote("My critique:\n\nhttps://vimeo.com/50")}\n\nThank you!")
      nested = quote("#{quote("https://vimeo.com/51")}\n\nhttps://vimeo.com/52")
      write(member, thread, "#{nested}\n\nhttps://vimeo.com/53")
      write(member, thread, quote("https://vimeo.com/41", name: "Leaving_Member"))

      expect(videos).to contain_exactly(
        ["https://vimeo.com/53", false],
        # The note says that it's the member's.
        ["https://vimeo.com/41", true],
      )
    end

    it "need a look when nobody can tell where a quote ends" do
      write(member, thread, "[quote=\"critic, post:2, topic:#{thread.id}\"]\nhttps://vimeo.com/50")

      expect(videos).to eq([["https://vimeo.com/50", false]])
    end

    it "need a look when they came with a post that staff gave to the member" do
      note_upload(41, critic.id)
      give(write(critic, thread, "https://vimeo.com/41\n\nhttps://vimeo.com/50"), member)

      expect(videos).to eq([["https://vimeo.com/50", false]])
    end
  end

  describe "a photograph in another member's post" do
    let(:photograph) { image(member, "blue") }
    let(:second) { image(member, "red") }
    let(:picture) { "![frost|690x460](#{photograph.short_url})" }
    # An address that Discourse makes for a smaller size.
    let(:smaller) { "/uploads/default/optimized/1X/#{photograph.sha1}_2_690x460.png" }

    def by_hand?(raw, files: [photograph])
      post = write(critic, thread, "#{raw}\n\nA critique.")
      show(files, post)
      preview_of(member)[:others_posts].find { |entry| entry[:id] == post.id }[:by_hand]
    end

    def quote_member(body)
      quote(body, name: "Leaving_Member", post: 1)
    end

    it "can be taken out on the page" do
      expect(by_hand?(picture)).to eq(false)
      expect(by_hand?(quote_member(picture))).to eq(false)
      expect(by_hand?(quote_member("#{picture}\n\nI like the light."))).to eq(false)
      expect(by_hand?(quote_member("<img src=\"#{smaller}\">"))).to eq(false)
      expect(by_hand?("#{quote_member(picture)}\n\nAgain: #{picture}")).to eq(false)
      expect(
        by_hand?(
          "#{quote_member(picture)}\n\n![b|1x1](#{second.short_url})",
          files: [photograph, second],
        ),
      ).to eq(false)
      expect(by_hand?(quote_member("My photograph"), files: [])).to eq(false)
    end

    it "counts a video and the picture that Discourse made of it as one" do
      SiteSetting.authorized_extensions = "png|mp4"
      video = Fabricate(:video_upload, user: member)
      preview = Fabricate(:image_upload, user: member, original_filename: "#{video.sha1}.png")

      raw = "![clip|video](#{video.short_url})"
      expect(by_hand?(raw, files: [video, preview])).to eq(false)
      expect(by_hand?(quote_member(raw), files: [video, preview])).to eq(false)
      expect(by_hand?("Your clip", files: [video, preview])).to eq(true)
    end

    it "needs an edit when no place on the page has it" do
      expect(by_hand?("My favorite of yours")).to eq(true)
      expect(by_hand?(quote_member("My photograph"))).to eq(true)
      # One of two.
      expect(by_hand?(quote_member(picture), files: [photograph, second])).to eq(true)
      expect(by_hand?(picture, files: [photograph, second])).to eq(true)
    end

    it "is gone from the post once the quote around it was ticked" do
      post = write(critic, thread, "#{quote_member(picture)}\n\nA critique.")
      show(photograph, post)

      close_account(member, admin, choose: ["#{post.id}-0"])

      expect(post.reload.raw).to eq("A critique.")
      expect(UploadReference.exists?(upload: photograph, target: post)).to eq(false)
    end
  end
end
