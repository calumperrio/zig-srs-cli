# Obsidian LeetCode Memory Tracker

A Zig-based CLI tool that implements spaced repetition for LeetCode problems tracked in an Obsidian vault. Calculates which problems are most "due" for review based on difficulty, recall confidence, and time since last solved.

## Why Zig?

**Full disclosure:** This is a learning project. I wanted to get more hands-on experience with Zig, so I built a tool for something I actually use. There are undoubtedly more optimal ways to solve this problem (a Python script would be ~50 lines)

## What It Does

This tool scans your Obsidian vault for LeetCode problem notes containing JSON metadata blocks and:

1. **Calculates a "due score"** using spaced repetition intervals
   - Higher scores = more overdue for review
   - Factors in: difficulty (1-5), recall confidence (0-5), and days since last solved
   - Uses intervals: 1, 2, 4, 7, 14, 30 days adjusted by difficulty

2. **Shows top 15 most due problems** sorted by priority

3. **Allows interactive updates** to recall level and last-solved date

### Expected Note Format

Your Obsidian markdown files should contain a JSON code block like this:

```markdown
# Two Sum

```json
{
  "difficulty": "1",
  "lastSolved": "2024-12-01",
  "recall": "3"
}
```

[Your notes about the problem...]
```

- **difficulty**: 1-5 (how hard the problem is)
- **recall**: 0-5 (how well you remember it)
- **lastSolved**: YYYY-MM-DD format

## Installation

### Prerequisites

- Zig 0.15.2 or later ([download here](https://ziglang.org/download/))

### Build

```bash
git clone <your-repo-url>
cd zig-obsidian-script
zig build
```

The binary will be in `./zig-out/bin/zig-obsidian-script`.

## Usage

Set the `OBSIDIAN_VAULT` environment variable to your vault's absolute path:

```bash
export OBSIDIAN_VAULT="/path/to/your/obsidian/vault"
./zig-out/bin/zig-obsidian-script
```

### Example Output

```
Top due notes:

 1. score=2.14 recall=2 diff=3 last=2024-11-15  -> LeetCode/Hard/Median of Two Sorted Arrays.md
 2. score=1.89 recall=3 diff=2 last=2024-11-20  -> LeetCode/Medium/3Sum.md
 3. score=1.45 recall=4 diff=1 last=2024-11-25  -> LeetCode/Easy/Valid Parentheses.md
...

Update which number? (enter to skip): 1
New recall 0-5 (blank = +1): 4
Updated: LeetCode/Hard/Median of Two Sorted Arrays.md
```

### How the Scoring Works

The tool uses a simple spaced repetition algorithm:

```
score = days_since_last_solved / expected_interval
```

Where `expected_interval` is determined by:
- Base interval from recall level: [1, 2, 4, 7, 14, 30] days
- Adjusted by difficulty: harder problems get shorter intervals
- Formula: `interval = base_interval / (1.0 + 0.15 * (difficulty - 3))`

Higher scores mean the problem is more overdue for review.

## Features

- Fast directory traversal using Zig's stdlib
- Proper memory management with allocator patterns
- Handles leap years correctly in date calculations
- Gracefully skips files without valid metadata
- Interactive CLI for updating recall confidence

