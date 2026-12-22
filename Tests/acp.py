"""Legacy entry point for the ten current ACP transport checks."""
from providers import verify
import concurrent.futures

if __name__ == '__main__':
    agents='agy opencode qwen copilot kilo droid kiro-cli devin gemini grok'.split()
    with concurrent.futures.ThreadPoolExecutor(max_workers=3) as executor:
        results=list(executor.map(verify,agents))
    for result in results:print(result)
    raise SystemExit(0 if all('ACP OK' in result for result in results) else 1)
