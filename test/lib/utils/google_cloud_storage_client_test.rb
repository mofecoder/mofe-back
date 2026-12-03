# frozen_string_literal: true

require 'test_helper'

class GoogleCloudStorageClientTest < ActiveSupport::TestCase
  test "get_source raises NotFoundError for a missing object" do
    skip 'fake-gcs-server が必要です' if ENV['MOFE_GCS_ENDPOINT'].blank?

    assert_raises(Google::Cloud::NotFoundError) do
      Utils::GoogleCloudStorageClient.get_source("missing/#{SecureRandom.uuid}")
    end
  end
end
