# frozen_string_literal: true

require "rails_helper"

describe DiscourseNpnCritiqueEngagement::EditorsPicksGallery do
  describe ".archive" do
    it "has three complete winners in every category of every past year" do
      expect(described_class.archive.keys).to eq((2018..2025).to_a.reverse)

      incomplete =
        described_class.archive.values.flat_map do |entry|
          entry["categories"].reject do |category|
            winners = category["winners"]
            winners.map { |winner| winner["place"] } == [1, 2, 3] &&
              winners.all? do |winner|
                # A former member's photograph is left out on purpose.
                winner["title"].present? &&
                  (
                    winner["photographer"].nil? || winner["image"]&.match?(/\A\h{40}\z/) ||
                      winner.values_at("image_url", "width", "height").all?
                  )
              end
          end
        end
      expect(incomplete).to eq([])
    end
  end
end

describe Jobs::NpnEditorsPicksCopies do
  it "makes the sizes the gallery is missing" do
    upload = Fabricate(:image_upload, width: 4000, height: 2000)
    upload.save!

    described_class.new.execute(upload_ids: [upload.id])

    expect(OptimizedImage.where(upload: upload).pluck(:width, :height)).to contain_exactly(
      [800, 400],
      [1200, 600],
    )
  end

  it "makes the square copies the front page is missing" do
    upload = Fabricate(:image_upload, width: 4000, height: 2000)
    upload.save!

    described_class.new.execute(upload_ids: [], square_upload_ids: [upload.id])

    expect(OptimizedImage.where(upload: upload).pluck(:width, :height)).to contain_exactly(
      [300, 300],
    )
  end
end
