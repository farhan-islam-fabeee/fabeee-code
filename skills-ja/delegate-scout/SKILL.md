---
name: delegate-scout
description: 広範な探索を Explore サブエージェントに任せ、その読み込みをこのコンテキストに入れない。質問が5ファイル程度を超えるときに使う。
---
# Explore への委任

1. `subagent` ツールを `subagent_type: "Explore"`（読み取り専用: read、bash、grep、find、ls）で呼ぶ。`prompt` には1回につき質問を1つと検索対象のディレクトリを、`description` には短い説明を渡す。
2. プロンプトの最後に必ず次の一文を付ける: *「300字以内で答えること: 主要なファイル（file:line 付き）、それらのつながり、未解決の疑問。コードの貼り付けは不要。」*
3. 同時実行は最大2つまで（2つ目は `run_in_background: true` にして、`get_subagent_result` で結果を受け取る）。
4. 要約を信頼する。開くのは編集する予定の `file:line` 参照1〜3件だけにし、`lean-read` を使う。
