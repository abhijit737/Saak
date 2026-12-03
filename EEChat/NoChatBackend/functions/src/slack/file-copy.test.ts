import { describe, expect, it } from 'vitest';

import { isAllowedSlackFileUrl, slackExportFileCandidates } from './file-copy';

describe('isAllowedSlackFileUrl', () => {
  it('accepts Slack file hosts over https', () => {
    expect(isAllowedSlackFileUrl('https://files.slack.com/files-pri/T-F/download')).toBe(
      true,
    );
    expect(isAllowedSlackFileUrl('https://slack.com/api/files.info')).toBe(true);
  });

  it('refuses anything that is not a Slack file host', () => {
    expect(isAllowedSlackFileUrl('https://evil.example/steal')).toBe(false);
    expect(isAllowedSlackFileUrl('http://files.slack.com/insecure')).toBe(false);
    expect(isAllowedSlackFileUrl('not-a-url')).toBe(false);
  });
});

describe('slackExportFileCandidates', () => {
  it('tries the usual unpacked-export locations', () => {
    expect(slackExportFileCandidates('orgs/o1/slack-import/export', 'F1', 'a.png')).toEqual([
      'orgs/o1/slack-import/export/__uploads/F1/a.png',
      'orgs/o1/slack-import/export/files/F1/a.png',
      'orgs/o1/slack-import/export/F1/a.png',
    ]);
  });
});
