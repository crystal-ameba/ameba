require "../../../spec_helper"

module Ameba::Rule::Security
  describe Confidence do
    describe "#lower" do
      it "returns the level below" do
        Confidence::High.lower.should eq Confidence::Medium
        Confidence::Medium.lower.should eq Confidence::Low
      end

      it "returns nil for the lowest level" do
        Confidence::Low.lower.should be_nil
      end
    end
  end
end
