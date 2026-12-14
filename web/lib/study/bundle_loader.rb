# frozen_string_literal: true

require 'aws-sdk-s3'
require 'json'
require_relative '../../models/material'
require_relative '../../models/schema'

module Study
  class BundleLoader
    def initialize(store:)
      @store = store
    end

    def load_for_module(module_id)
      materials = Material.new(store: @store).list(module_id)
      bundles = materials.filter_map { |mat| read_bundle(mat) }
      {
        assets: bundles.flat_map { |b| b[:assets] }.uniq,
        excerpts: bundles.flat_map { |b| b[:excerpts] }
      }
    end

    def presign_asset_url(s3_key, account_id:)
      key = s3_key.to_s
      return nil unless key.start_with?(Schema.s3_student_prefix(account_id))

      Aws::S3::Presigner.new(client: @store.s3).presigned_url(
        :get_object, bucket: @store.bucket_name, key:, expires_in: 900
      )
    end

    # Returns `session` with fresh presigned URLs for the current turn's
    # `asset_keys` in `asset_urls`. The URLs expire after 15 minutes, so they're
    # added on every read and never saved to `TURN#active`.
    def hydrate_turn_urls(session, account_id:)
      keys = Array(session.dig('current_turn', 'asset_keys'))
      urls = keys.filter_map { |k| presign_asset_url(k, account_id:) }
      session.merge('current_turn' => session['current_turn'].merge('asset_urls' => urls))
    end

    private def read_bundle(mat)
      bundle_key = mat['bundle_s3_key'].to_s
      return nil if bundle_key.empty?

      raw = @store.s3.get_object(bucket: @store.bucket_name, key: bundle_key).body.read
      units = Array(JSON.parse(raw)['units']).reject { |u| u['skip_assessment'] }
      extract_bundle_fields(units)
    rescue StandardError
      nil
    end

    private def extract_bundle_fields(units)
      {
        assets: units.flat_map { |u| Array(u['asset_keys']) },
        excerpts: units.map { |u| u['markdown'].to_s }.reject(&:empty?)
      }
    end
  end
end
