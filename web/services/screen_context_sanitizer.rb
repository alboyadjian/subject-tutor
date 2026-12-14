# frozen_string_literal: true

require 'json'
require_relative '../services/pii_guard'

# Whitelists and size-caps client-submitted Screen context before saving a
# `FEEDBACK#` item.
class ScreenContextSanitizer
  MAX_CONTEXT_BYTES = 32 * 1024
  TRUNCATED_SUFFIX = ' [truncated]'
  TIGHT_TRUNCATED_SUFFIX = '[truncated]'

  def self.sanitize!(raw_context)
    new(raw_context).sanitize!
  end

  def initialize(raw_context)
    @raw_context = raw_context
  end

  # Keeps only `items`, `path`, `appVersion`, and `viewport`, strips any
  # `PiiGuard::FORBIDDEN_PII_KEYS` entries from `items`, and shrinks the longest
  # `items` strings until JSON size fits within `MAX_CONTEXT_BYTES` (32 KB).
  #
  # Raises `ArgumentError` if `raw_context` is not a Hash or if non-item
  # metadata alone exceeds 32 KB.
  def sanitize!
    raise ArgumentError, 'Screen context must be a JSON object.' unless @raw_context.is_a?(Hash)

    context = extract_allowed_context
    fit_within_limit!(context)
  end

  private def extract_allowed_context
    context = {}
    assign_if_present(context, 'items', sanitize_items(fetch_key('items')))
    assign_if_present(context, 'path', fetch_key('path')&.to_s)
    assign_if_present(context, 'appVersion', fetch_key('appVersion')&.to_s)
    assign_if_present(context, 'viewport', sanitize_viewport(fetch_key('viewport')))
    context
  end

  private def fetch_key(name)
    @raw_context[name] || @raw_context[name.to_sym]
  end

  private def assign_if_present(target, key, value)
    target[key] = value unless value.nil?
  end

  private def sanitize_items(raw_items)
    return nil unless raw_items.is_a?(Hash)

    raw_items.each_with_object({}) do |(raw_key, raw_value), sanitized|
      key = raw_key.to_s
      next if PiiGuard::FORBIDDEN_PII_KEYS_LOWER.include?(key.downcase)

      sanitized[key] = raw_value.is_a?(Array) ? raw_value.map(&:to_s) : raw_value.to_s
    end
  end

  private def sanitize_viewport(raw_viewport)
    return nil unless raw_viewport.is_a?(Hash)

    width = raw_viewport['width'] || raw_viewport[:width]
    height = raw_viewport['height'] || raw_viewport[:height]
    return nil if width.nil? && height.nil?

    { 'height' => height.to_i, 'width' => width.to_i }
  end

  private def fit_within_limit!(context)
    while serialized_bytes(context) > MAX_CONTEXT_BYTES
      excess = serialized_bytes(context) - MAX_CONTEXT_BYTES
      break unless shrink_longest_item?(context['items'], excess)
    end

    if serialized_bytes(context) > MAX_CONTEXT_BYTES
      raise ArgumentError, 'Screen context metadata exceeds the 32 KB limit.'
    end

    context
  end

  private def serialized_bytes(context)
    JSON.generate(context).bytesize
  end

  private def shrink_longest_item?(items, excess)
    target = find_longest_item_entry(items)
    return false unless target

    container, index_or_key, text = target
    return false if text.empty?

    shrunk = truncate_string_by_bytes(text, excess)
    return false if shrunk == text

    container[index_or_key] = shrunk
    true
  end

  private def find_longest_item_entry(items)
    return nil unless items.is_a?(Hash) && !items.empty?

    entries = items.flat_map do |key, value|
      if value.is_a?(Array)
        value.each_with_index.map { |entry, idx| [value, idx, entry] }
      else
        [[items, key, value]]
      end
    end
    entries.max_by { |_, _, text| text.bytesize }
  end

  private def truncate_string_by_bytes(text, excess)
    suffix = select_suffix(text)
    target_bytes = [text.bytesize - excess - suffix.bytesize, 0].max
    return '' if target_bytes.zero? && text.bytesize <= suffix.bytesize

    "#{take_prefix_bytes(text, target_bytes)}#{suffix}"
  end

  private def select_suffix(text)
    text.bytesize > TRUNCATED_SUFFIX.bytesize + 8 ? TRUNCATED_SUFFIX : TIGHT_TRUNCATED_SUFFIX
  end

  private def take_prefix_bytes(text, max_bytes)
    chars = +''
    text.each_char do |char|
      break if chars.bytesize + char.bytesize > max_bytes

      chars << char
    end
    chars
  end
end
