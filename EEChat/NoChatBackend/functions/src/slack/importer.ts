/**
 * Turning a Slack export into nochat history.
 *
 * The design goal is that after an import a channel looks like it always lived here:
 * messages in the right order, threads intact, mentions pointing at real people, reactions
 * attached, files still openable.
 *
 * This file is the entry point. The work is split by stage, because each stage has a
 * different failure mode and a different testing story:
 *
 *  - `plan` decides what will happen. Pure, so it is fully unit tested.
 *  - `structure` writes the members and channels messages will hang from.
 *  - `message-writer` converts and writes the messages themselves.
 *  - `messages` holds the text an admin reads when something is missing.
 */

export {
  buildImportPlan,
  buildPreflight,
  type ChannelPlan,
  type ImportedChannelKind,
  type ImportPlan,
  type ImportPlanOptions,
  type ResolvedUser,
} from './plan';

export { writeStructure } from './structure';

export {
  importChannelMessages,
  type AttachmentPathResolver,
  type ChannelImportOptions,
  type MessageImportResult,
} from './message-writer';

export {
  archiveFolderCandidates,
  isSlackDailyFile,
  readChannelMessages,
} from './archive-files';

export {
  executeImportJob,
  markImportFailed,
  type ImportExecutionOptions,
  type ImportExecutionResult,
} from './runner';

export { MIGRATION_ERRORS, MIGRATION_WARNINGS } from './messages';
