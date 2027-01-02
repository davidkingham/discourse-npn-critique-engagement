# frozen_string_literal: true

describe DiscourseNpnCritiqueEngagement::AccountClosing::Excerpts do
  fab!(:photograph, :image_upload)
  fab!(:rework, :image_upload)

  def excerpts(raw)
    described_class.new(
      raw,
      usernames: %w[Leaving_Member older_name],
      post_addresses: Set[[7, 1]],
      photographs: [photograph.sha1],
      pictures: [rework.sha1],
    )
  end

  def kinds(raw)
    excerpts(raw).places.map(&:kind)
  end

  def without_all(raw)
    found = excerpts(raw)
    found.without(found.places.each_index.to_a)
  end

  it "finds quotes of the member by name, by earlier name and by address" do
    expect(kinds("[quote=\"Leaving_Member, post:1, topic:9\"]\na\n[/quote]")).to eq(%w[quote])
    expect(kinds("[quote=older_name]a[/quote]")).to eq(%w[quote])
    expect(kinds("[quote=\"Some Name, post:1, topic:7, username:leaving_member\"]a[/quote]")).to eq(
      %w[quote],
    )
    expect(kinds("[quote=\"renamed, post:1, topic:7\"]a[/quote]")).to eq(%w[quote])
  end

  it "gives a text without its quotes, also with one in another" do
    {
      "a\n[quote=\"x, post:1, topic:2\"]\nb\n[/quote]\nc" => "a c",
      "a [QUOTE]b[/QUOTE] c" => "a c",
      "a [quote=x]b [quote=y]c[/quote] d[/quote] e [quote=z]f[/quote] g" => "a e g",
      "a [quote=x]b [quote=y]c[/quote] d" => "a [quote=x]b d",
      "a [/quote] [quoted] b" => "a [/quote] [quoted] b",
    }.each { |raw, left| expect(described_class.without_quotes(raw).squish).to eq(left) }
  end

  it "leaves quotes of other members alone" do
    expect(kinds("[quote=\"somebody, post:2, topic:7\"]Leaving_Member says[/quote]")).to eq([])
    expect(kinds("[quote=\"Leaving_Member2, post:3, topic:7\"]a[/quote]")).to eq([])
    expect(kinds("[quote]Leaving_Member[/quote]")).to eq([])
  end

  it "takes out a quote inside somebody else's quote, and only that" do
    raw =
      "[quote=\"somebody\"]\nbefore\n[quote=\"Leaving_Member\"]\na\n[/quote]\nafter\n[/quote]\n\nMine."

    expect(without_all(raw)).to eq("[quote=\"somebody\"]\nbefore\n\nafter\n[/quote]\n\nMine.")
  end

  it "treats a quote with another quote in it as one place" do
    raw = "[quote=\"Leaving_Member\"]a [quote=\"somebody\"]b[/quote] c[/quote]\n\nMine."

    expect(kinds(raw)).to eq(%w[quote])
    expect(without_all(raw)).to eq("Mine.")
  end

  it "doesn't touch a quote that was never closed" do
    raw = "[quote=\"Leaving_Member\"]\na\n\nMine."

    expect(kinds(raw)).to eq([])
    expect(without_all(raw)).to eq(raw)
  end

  it "finds pictures in the ways that a post can show them" do
    short = photograph.short_url

    expect(kinds("![a|1x1](#{short})")).to eq(%w[photograph])
    expect(kinds("[![a|1x1](#{short})](https://example.com)")).to eq(%w[photograph])
    expect(kinds("<img src=\"#{short}\">")).to eq(%w[photograph])
    expect(kinds("See #{Discourse.base_url}#{photograph.url}")).to eq(%w[photograph])
    expect(kinds("![a|1x1](#{rework.short_url})")).to eq(%w[other_picture])
    expect(kinds("![a|1x1](upload://somethingelse.png)")).to eq([])
  end

  it "takes out only what was ticked and keeps the words around it" do
    raw = <<~MD.strip
      First.

      ![a|1x1](#{photograph.short_url})

      Second.

      ![b|1x1](#{rework.short_url})

      Third.
    MD
    found = excerpts(raw)

    expect(found.without([])).to eq(raw)
    expect(found.without([0])).to eq("First.\n\nSecond.\n\n![b|1x1](#{rework.short_url})\n\nThird.")
    expect(found.without([0, 1])).to eq("First.\n\nSecond.\n\nThird.")
  end

  it "leaves a note when nothing else was in the post" do
    expect(without_all("![a|1x1](#{photograph.short_url})")).to eq("Photograph removed.")
    expect(without_all("[quote=\"Leaving_Member\"]a[/quote]")).to eq("Quote removed.")
  end
end
