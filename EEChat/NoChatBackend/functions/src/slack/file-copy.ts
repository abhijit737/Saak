/**
 * Copies a Slack file into our Cloud Storage during an import.
 *
 * The resolver is injected into the message writer so a missing or expired
 * Slack file skips the attachment rather than dropping the message text.
 * Destinations are idempotent: a resume of a timed-out import reuses a file
 * that was already copied.
 */

import { getStorage } from 'firebase-admin/storage';
import { logger } from 'firebase-functions/v2';

import {
  CREDENTIAL_KEYS,
  NETWORK_POLICY,
  THIRD_PARTY_ENDPOINTS,
  optionalCredential,
} from '../connections/connections';
import { StoragePaths } from '../constants/paths';
import type { SlackFile } from './types';
import type { AttachmentPathResolver } from './message-writer';

const SLACK_FILE_HOSTS = new Set([
  new URL(THIRD_PARTY_ENDPOINTS.slackFiles).hostname,
  new URL(THIRD_PARTY_ENDPOINTS.slackApi).hostname,
]);

/** True when [url] is a Slack file host we are willing to fetch. */
export function isAllowedSlackFileUrl(url: string): boolean {
  try {
    const parsed = new URL(url);
    if (parsed.protocol !== 'https:') return false;
    return SLACK_FILE_HOSTS.has(parsed.hostname);
  } catch {
    return false;
  }
}

/** Storage object paths to try inside an unpacked Slack export. */
export function slackExportFileCandidates(
  archivePrefix: string,
  fileId: string,
  fileName: string,
): string[] {
  const root = archivePrefix.replace(/\/$/, '');
  return [
    `${root}/__uploads/${fileId}/${fileName}`,
    `${root}/files/${fileId}/${fileName}`,
    `${root}/${fileId}/${fileName}`,
  ];
}

export function createSlackAttachmentResolver(options: {
  organizationId: string;
  importId: string;
  bucketName: string;
  archivePrefix?: string;
  onCopied?: () => void;
  onSkipped?: () => void;
}): AttachmentPathResolver {
  const token = optionalCredential(CREDENTIAL_KEYS.slackBotToken);
  const seen = new Map<string, string | null>();

  return async (file: SlackFile): Promise<string | null> => {
    const fileId = file.id;
    if (fileId === undefined || fileId.length === 0) {
      options.onSkipped?.();
      return null;
    }
    const cached = seen.get(fileId);
    if (cached !== undefined) {
      return cached;
    }

    const fileName = sanitizeFileName(file.name ?? file.title ?? 'file');
    const destination = StoragePaths.slackImportFile(
      options.organizationId,
      options.importId,
      fileId,
      fileName,
    );

    const bucket = getStorage().bucket(options.bucketName);
    const object = bucket.file(destination);
    const [alreadyThere] = await object.exists();
    if (alreadyThere) {
      seen.set(fileId, destination);
      options.onCopied?.();
      return destination;
    }

    const fromExport = await copyFromExport({
      bucket,
      archivePrefix: options.archivePrefix,
      fileId,
      fileName,
      object,
    });
    if (fromExport) {
      seen.set(fileId, destination);
      options.onCopied?.();
      return destination;
    }

    const downloadUrl = file.url_private_download ?? file.url_private;
    if (token === null || downloadUrl === undefined || !isAllowedSlackFileUrl(downloadUrl)) {
      logger.info('Slack file skipped (no token or host not allowed)', {
        organizationId: options.organizationId,
        fileId,
      });
      seen.set(fileId, null);
      options.onSkipped?.();
      return null;
    }

    try {
      const bytes = await downloadSlackFile(downloadUrl, token);
      await object.save(bytes, {
        resumable: false,
        metadata: {
          contentType: file.mimetype ?? 'application/octet-stream',
        },
      });
      seen.set(fileId, destination);
      options.onCopied?.();
      return destination;
    } catch (error) {
      logger.warn('Slack file copy failed', {
        organizationId: options.organizationId,
        fileId,
        error: error instanceof Error ? error.message : 'unknown',
      });
      seen.set(fileId, null);
      options.onSkipped?.();
      return null;
    }
  };
}

function sanitizeFileName(name: string): string {
  return name.replace(/[/\\]/g, '_').slice(0, 260);
}

async function copyFromExport(options: {
  bucket: ReturnType<ReturnType<typeof getStorage>['bucket']>;
  archivePrefix: string | undefined;
  fileId: string;
  fileName: string;
  object: ReturnType<ReturnType<ReturnType<typeof getStorage>['bucket']>['file']>;
}): Promise<boolean> {
  if (options.archivePrefix === undefined || options.archivePrefix.length === 0) {
    return false;
  }

  for (const candidate of slackExportFileCandidates(
    options.archivePrefix,
    options.fileId,
    options.fileName,
  )) {
    const source = options.bucket.file(candidate);
    const [exists] = await source.exists();
    if (!exists) continue;
    await source.copy(options.object);
    return true;
  }

  const prefixes = [
    `${options.archivePrefix.replace(/\/$/, '')}/__uploads/${options.fileId}/`,
    `${options.archivePrefix.replace(/\/$/, '')}/files/${options.fileId}/`,
  ];
  for (const prefix of prefixes) {
    const [files] = await options.bucket.getFiles({ prefix, maxResults: 3 });
    const first = files[0];
    if (first === undefined) continue;
    await first.copy(options.object);
    return true;
  }
  return false;
}

async function downloadSlackFile(
  url: string,
  token: string,
): Promise<Buffer> {
  const controller = new AbortController();
  const timer = setTimeout(
    () => controller.abort(),
    NETWORK_POLICY.slackFileTimeoutMs,
  );
  try {
    const response = await fetch(url, {
      method: 'GET',
      headers: { Authorization: `Bearer ${token}` },
      signal: controller.signal,
      redirect: 'follow',
    });
    if (!response.ok) {
      throw new Error(`Slack file HTTP ${response.status}`);
    }
    const body = Buffer.from(await response.arrayBuffer());
    return body;
  } finally {
    clearTimeout(timer);
  }
}
