#!/bin/bash

# 実行用のサンプルです。
# コーディングエージェントなどを使って適宜書き換えてご利用ください。

set -e

# スクリプトのディレクトリに移動
cd "$(dirname "$0")"

# Homebrewなどのパスを通す（cronや別環境からの実行対策）
export PATH="/opt/homebrew/bin:/usr/local/bin:$PATH"

# このスクリプトで起動したollamaのプロセスID（終了時にStopする対象）
OLLAMA_PID=""
PRELOAD_PID=""

# スクリプト終了時（python完了・エラー・割り込みを問わず）に、
# 自分が起動したollamaだけを停止する
cleanup_ollama() {
    if [ -n "$PRELOAD_PID" ]; then
        kill "$PRELOAD_PID" 2>/dev/null || true
    fi
    if [ -n "$OLLAMA_PID" ] && kill -0 "$OLLAMA_PID" 2>/dev/null; then
        echo "起動したOllamaを停止します..."
        # ollama serveの配下（ollama runner等）も一緒に止める
        pkill -TERM -P "$OLLAMA_PID" 2>/dev/null || true
        kill -TERM "$OLLAMA_PID" 2>/dev/null || true
        wait "$OLLAMA_PID" 2>/dev/null || true
        echo "Ollamaを停止しました。"
    fi
}
trap cleanup_ollama EXIT

# ollamaが実行されていない場合、ollama serveをする
if ! curl -s --connect-timeout 2 http://localhost:11434 >/dev/null 2>&1; then
    if ! command -v ollama >/dev/null 2>&1; then
        echo "エラー: ollama コマンドが見つかりません。インストールまたはPATHを確認してください。" >&2
        exit 1
    fi

    echo "Ollamaが起動していないため、ollama serveを起動します..."
    ollama serve >/dev/null 2>&1 &
    OLLAMA_PID=$!

    # 起動完了を待機（最大30秒）
    TIMEOUT=30
    while ! curl -s --connect-timeout 1 http://localhost:11434 >/dev/null 2>&1; do
        sleep 1
        TIMEOUT=$((TIMEOUT - 1))
        if [ "$TIMEOUT" -le 0 ]; then
            echo "エラー: Ollamaの起動待機がタイムアウトしました。" >&2
            exit 1
        fi
    done
    echo "Ollamaの起動を確認しました。"
    echo "続いて、gemma4:e4b-mlxを先読みします。"
    # プリロード
    # echo "こんにちは" | ollama run gemma4:e4b-mlx &
    curl -s http://localhost:11434/api/generate \
        -d '{
            "model": "gemma4:e4b-mlx",
            "keep_alive": -1
        }' \
        -o /dev/null \
        > /dev/null 2>&1 &
    PRELOAD_PID=$!
fi

# venvを有効にする
if [ -f ".venv/bin/activate" ]; then
    source .venv/bin/activate
else
    echo "エラー: .venv/bin/activate が見つかりません。" >&2
    exit 1
fi

# 実行する（run.shに渡した引数はそのまま fetch_send.py に渡す）
# 例: ./run.sh --llm gemini
# --llm を指定しなかったときだけデフォルトの ollama を付ける
ARGS=("$@")
if [[ ! " ${ARGS[*]} " =~ (^|[[:space:]])--llm([[:space:]]|$) ]]; then
    ARGS=(--llm ollama "${ARGS[@]}")
fi
# python fetch_send.py "${ARGS[@]}"

python fetch_send.py --llm ollama
