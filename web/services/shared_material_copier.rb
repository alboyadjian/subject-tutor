# frozen_string_literal: true

require 'json'
require 'uri'
require_relative '../models/material'
require_relative '../models/schema'

# Copies a shared module's uploaded Materials, S3 files, and rewritten
# `bundle.json` asset keys into another student's `students/<account_id>/`
# prefix without calling any LLM.
class SharedMaterialCopier
  def initialize(store:)
    @store = store
  end

  # Duplicates every non-pending Material from `source_module_id` into `new_mod`.
  def copy_all!(source_module_id:, new_mod:, has_map:)
    Material.new(store: @store).list(source_module_id).each do |mat|
      next if mat['ingestion_status'] == 'pending'

      copy_one!(mat, new_mod, has_map)
    end
  end

  private def copy_one!(mat, new_mod, has_map)
    account_id = new_mod['owner_account_id']
    module_id = new_mod['module_id']
    mat_id = mat['material_id']
    new_raw = Schema.s3_raw_material_key(account_id, module_id, mat_id, mat['filename'])
    copy_s3_object(mat['raw_s3_key'], new_raw)
    new_bundle = copy_bundle_if_present(mat, account_id, module_id)
    @store.put_item(build_material_record(mat, new_mod, new_raw, new_bundle, has_map))
  end

  private def copy_bundle_if_present(mat, account_id, module_id)
    src_bundle = mat['bundle_s3_key'].to_s
    return nil if src_bundle.empty?

    parsed = read_s3_json(src_bundle)
    rewritten = rewrite_bundle_assets(parsed, account_id, module_id, mat['material_id'])
    dest_key = Schema.s3_normalized_bundle_key(account_id, module_id, mat['material_id'])
    @store.s3.put_object(bucket: @store.bucket_name, key: dest_key,
                         body: JSON.generate(rewritten), content_type: 'application/json')
    dest_key
  end

  private def read_s3_json(key)
    JSON.parse(@store.s3.get_object(bucket: @store.bucket_name, key:).body.read)
  end

  private def rewrite_bundle_assets(parsed, account_id, module_id, mat_id)
    key_map = copy_unique_assets(parsed['units'], account_id, module_id, mat_id)
    units = Array(parsed['units']).map do |unit|
      assets = Array(unit['asset_keys']).map { |k| key_map.fetch(k, k) }
      unit.merge('asset_keys' => assets)
    end
    parsed.merge('units' => units)
  end

  private def copy_unique_assets(units, account_id, module_id, mat_id)
    Array(units).flat_map { |u| Array(u['asset_keys']) }.uniq.each_with_object({}) do |src, map|
      dest = Schema.s3_normalized_asset_key(account_id, module_id, mat_id, File.basename(src))
      copy_s3_object(src, dest)
      map[src] = dest
    end
  end

  private def build_material_record(mat, new_mod, new_raw, new_bundle, has_map)
    status = copied_status(new_bundle, has_map)
    {
      Schema::PK => Schema.module_pk(new_mod['module_id']),
      Schema::SK => Schema.material_sk(mat['material_id']),
      'bundle_s3_key' => new_bundle, 'byte_size' => mat['byte_size'].to_i,
      'created_at' => mat['created_at'], 'filename' => mat['filename'],
      'ingestion_status' => status, 'material_id' => mat['material_id'],
      'mime_type' => mat['mime_type'].to_s, 'module_id' => new_mod['module_id'],
      'raw_s3_key' => new_raw, 'role' => mat['role'], 'total_units' => mat['total_units']
    }.compact
  end

  private def copied_status(new_bundle, has_map)
    return 'uploaded' unless new_bundle

    has_map ? 'ingested' : 'extracted'
  end

  private def copy_s3_object(src_key, dest_key)
    encoded_path = src_key.to_s.split('/').map { |seg| URI.encode_uri_component(seg) }.join('/')
    @store.s3.copy_object(
      bucket: @store.bucket_name, copy_source: "#{@store.bucket_name}/#{encoded_path}",
      key: dest_key
    )
  end
end
