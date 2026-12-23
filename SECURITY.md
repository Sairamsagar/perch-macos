# Security reporting

Use **Security → Advisories → Report a vulnerability** once private vulnerability reporting is enabled on the GitHub repository. If the button is unavailable, contact the maintainer privately and ask for a secure reporting channel before sending details. Keep security findings out of public issues.

Include the Quindeo version, macOS version, provider, affected component, and impact. Redact credentials, prompts, paths and personal data. The latest reviewed release is the supported version.

Quindeo runs provider CLIs using your macOS user account. The provider controls its own permissions and sends requests to its service. Quindeo’s socket is local to the user account. That boundary does not isolate applications already running under the same account. Use trusted project folders and inspect an approval before allowing it. Terminal hooks, saved image capture and scheduled follow-ups are optional.
