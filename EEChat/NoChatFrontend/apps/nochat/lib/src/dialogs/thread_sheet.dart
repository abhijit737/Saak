import 'package:flutter/material.dart';
import 'package:nochat_core/nochat_core.dart';
import 'package:nochat_data/nochat_data.dart';

import '../constants/constants.dart';
import '../widgets/composer.dart';
import '../widgets/message_list.dart';

Future<void> showThreadSheet({
  required BuildContext context,
  required ChatRepository chat,
  required OrganizationSession session,
  required Channel channel,
  required Message root,
  required AuthorizationService authorization,
  required Map<String, String> memberNames,
  required Map<String, String> channelNames,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (context) {
      final post = authorization.canPostToChannel(session.authority, channel);
      return SizedBox(
        height: MediaQuery.of(context).size.height * 0.85,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.all(16),
              child: Row(
                children: [
                  Text(
                    ChatStrings.threadTitle,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  const Spacer(),
                  IconButton(
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
            ),
            Expanded(
              child: MessageList(
                repository: chat,
                organizationId: session.id,
                channel: channel,
                authority: session.authority,
                memberNames: memberNames,
                channelNames: channelNames,
                threadRootId: root.id,
              ),
            ),
            Composer(
              channel: channel,
              denial: post is Denied ? post : null,
              onSend: (body) => chat.sendMessage(
                organizationId: session.id,
                channelId: channel.id,
                authorId: session.authority.userId,
                body: body,
                threadRootId: root.id,
              ),
              onTyping: () => chat.setTyping(
                organizationId: session.id,
                channelId: channel.id,
                userId: session.authority.userId,
              ),
            ),
          ],
        ),
      );
    },
  );
}
