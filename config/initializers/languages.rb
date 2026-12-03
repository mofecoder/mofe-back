# frozen_string_literal: true

# 言語一覧。元は judge リポジトリの languages.toml で、judge の
# `tools/sync-languages.sh <backend のパス>` が config/languages.json にコピーする。直接編集しない。
Rails.application.config.x.languages =
  JSON.parse(Rails.root.join('config/languages.json').read).map(&:freeze).freeze

# 絞り込みに使う言語グループ。languages.json の最上位の key を対応付ける。
Rails.application.config.x.language_groups =
  YAML.safe_load_file(Rails.root.join('config/language_groups.yml'), freeze: true)

# 新旧のジャッジの並行運用で出す言語。old（デフォルト）/ both / new。app/models/language.rb を参照。
# 不正な値なら起動しない（Language.parse_mode）。Language は autoload なので after_initialize で読む。
Rails.application.config.after_initialize do
  Rails.application.config.x.judge_languages = Language.parse_mode(ENV.fetch('MOFE_JUDGE_LANGUAGES', nil))
end
