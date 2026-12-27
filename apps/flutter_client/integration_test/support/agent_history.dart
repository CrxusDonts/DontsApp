import 'dart:io';

import 'package:dontsapp_client/features/agent/agent_conversation_list_items.dart';
import 'package:dontsapp_client/features/agent/agent_home.dart';
import 'package:dontsapp_client/features/agent/agent_home_widgets.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart' show IconButton, Text;
import 'package:flutter_test/flutter_test.dart';

Finder get agentHome => find.byType(AgentHome);

// Generated titles can change between the API response and the next frame.
// Desktop shows history in the sidebar even when the home panel is visible.
Finder agentHistoryEntry(String id) => find.byElementPredicate((element) {
  final text = element.widget;
  if (text is! Text) return false;
  final row = Platform.isAndroid || Platform.isIOS
      ? element
            .findAncestorWidgetOfExactType<AgentHomeQuickResumeRow>()
            ?.conversation
      : element
            .findAncestorWidgetOfExactType<AgentConversationTile>()
            ?.conversation;
  // With local execution enabled the history separates cloud and local IDs.
  return row != null &&
      (row['id'] == id || row['id'] == 'cloud:$id') &&
      row['title'] == text.data;
}, description: '会话历史中的目标会话');

Finder get newAgentConversation => Platform.isAndroid || Platform.isIOS
    ? find.byTooltip('新对话')
    : find.widgetWithText(AgentSidebarActionRow, '新对话');

// The draft, model and conversation can finish loading on different frames.
Finder get enabledAgentSend => find.byWidgetPredicate(
  (widget) =>
      widget is IconButton &&
      widget.tooltip == '发送' &&
      widget.onPressed != null,
  description: '可用的发送按钮',
);
