require "test_helper"

class PinTest < ActiveSupport::TestCase
  setup do
    @file = Tempfile.new([ "pin-model", ".md" ])
    @file.write("# Pin Test")
    @file.close
    @document = Document.open(@file.path)
  end

  teardown do
    @file&.unlink if @file && File.exist?(@file.path)
  end

  test "pin_document! creates a delegated PinnedFile and Pin idempotently" do
    first_pin = Pin.pin_document!(@document)
    second_pin = Pin.pin_document!(@document)

    assert_equal first_pin.id, second_pin.id
    assert first_pin.pinned_file?
    assert_instance_of PinnedFile, first_pin.pinnable
    assert_equal @document, first_pin.pinnable.document
    assert @document.reload.pinned?
  end

  test "enforces uniqueness per pinnable" do
    pinned_file = PinnedFile.create!(document: @document)
    Pin.create!(pinnable: pinned_file)

    duplicate = Pin.new(pinnable: pinned_file)
    assert_not duplicate.valid?
  end

  test "ordered scope returns newest pins first" do
    second_file = Tempfile.new([ "pin-second", ".md" ])
    second_file.write("# Second")
    second_file.close
    second_doc = Document.open(second_file.path)

    older = Pin.pin_document!(@document)
    older.update_column(:created_at, 2.days.ago)
    newer = Pin.pin_document!(second_doc)

    assert_equal [ newer.id, older.id ], Pin.ordered.pluck(:id)
  ensure
    second_file&.unlink
  end

  test "destroying pin destroys PinnedFile but keeps Document" do
    pin = Pin.pin_document!(@document)

    assert_difference -> { Pin.count } => -1, -> { PinnedFile.count } => -1, -> { Document.count } => 0 do
      pin.destroy!
    end
  end

  test "destroying document purges PinnedFile and Pin" do
    Pin.pin_document!(@document)

    assert_difference -> { Document.count } => -1, -> { PinnedFile.count } => -1, -> { Pin.count } => -1 do
      @document.destroy!
    end
  end

  test "exists_on_disk? reflects whether the file is present on disk" do
    pin = Pin.pin_document!(@document)
    assert pin.pinnable.exists_on_disk?

    File.delete(@file.path)
    assert_not pin.pinnable.exists_on_disk?
  end
end
