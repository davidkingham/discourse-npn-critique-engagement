# frozen_string_literal: true

describe DiscourseNpnCritiqueEngagement::AccountClosing::Files do
  fab!(:admin)
  fab!(:other, :user)
  fab!(:member, :user)
  fab!(:photograph) { Fabricate(:image_upload, user: member) }
  fab!(:used) { Fabricate(:image_upload, user: member) }
  fab!(:late) { Fabricate(:image_upload, user: member) }
  fab!(:somebody_elses) { Fabricate(:image_upload, user: other) }

  let(:closure) do
    DiscourseNpnCritiqueEngagement::AccountClosure.create!(
      user_id: member.id,
      acting_user_id: admin.id,
      state: "files",
      file_ids: [photograph.id, used.id],
      closed_at: Time.zone.now,
    )
  end

  before { UploadReference.create!(upload: used, target: Fabricate(:post, user: other)) }

  it "deletes the member's files, also one that came in late, and keeps what a post shows" do
    going = [photograph.id, late.id]
    described_class.new(closure).delete

    expect(Upload.where(id: going)).to be_empty
    expect(used.reload.user_id).to eq(Discourse::SYSTEM_USER_ID)
    expect(Upload.exists?(somebody_elses.id)).to eq(true)
    expect(closure.reload.state).to eq("closed")
    expect(closure.result).to include("files_deleted" => 2, "files_kept" => 1, "files_failed" => 0)
  end

  it "keeps a file that somebody else uploaded too" do
    UserUpload.create!(user: other, upload: photograph)

    described_class.new(closure).delete

    expect(Upload.exists?(photograph.id)).to eq(true)
  end

  it "says when a file couldn't be deleted, and goes on with it the next time" do
    Upload.any_instance.stubs(:destroy!).raises(StandardError.new("storage"))
    Discourse.stubs(:warn_exception)
    described_class.new(closure).delete

    expect(closure.reload.state).to eq("files")
    expect(closure.result["files_failed"]).to eq(2)
    expect(closure.file_ids).to contain_exactly(photograph.id, late.id)

    Upload.any_instance.unstub(:destroy!)
    described_class.new(closure).delete

    expect(closure.reload.state).to eq("closed")
    expect(closure.result).to include("files_deleted" => 2, "files_failed" => 0)
  end
end
