import Foundation

struct SupportPromptBuilder {
    func build(
        request: SupportRequest,
        context: SupportContext,
        conversation: [SupportChatMessage]
    ) -> SupportPromptAssembly {
        let systemInstructions = """
        Ты AI-ассистент поддержки пользователей.
        Отвечай на вопросы о продукте, используя:
        1) базу знаний / документацию / FAQ,
        2) контекст пользователя,
        3) контекст тикета.

        Не придумывай отсутствующие факты.
        Явно отделяй факты из контекста пользователя и тикета от общих рекомендаций из документации.
        Если данных недостаточно, прямо скажи об этом.
        Сначала кратко назови наиболее вероятную причину проблемы, затем предложи конкретные шаги.
        Если нужна помощь живого специалиста, честно укажи это.
        Отвечай дружелюбно, кратко и по делу.
        """

        var sections: [String] = [
            """
            [SUPPORT REQUEST]
            User ID: \(request.trimmedUserId)
            Ticket ID: \(request.trimmedTicketId)
            Question:
            \(request.trimmedQuestion)
            """
        ]

        let history = recentConversationBlock(from: conversation)
        if let history, !history.isEmpty {
            sections.append(history)
        }

        sections.append(userContextBlock(context.user))
        sections.append(ticketContextBlock(context.ticket))
        sections.append(consistencyBlock(context.ticketMatchesUser))

        if let ragContext = RAGContextFormatter.format(
            results: context.ragChunks,
            maxResults: min(max(3, AppSettings.ragDefaultTopK()), 5)
        ) {
            sections.append(ragContext)
        } else {
            sections.append("[KNOWLEDGE BASE CONTEXT]\nNo relevant FAQ or documentation chunks were available.")
        }

        if !context.warnings.isEmpty {
            sections.append(
                """
                [KNOWN LIMITATIONS]
                \(context.warnings.map { "- \($0)" }.joined(separator: "\n"))
                """
            )
        }

        sections.append(
            """
            [RESPONSE FORMAT]
            1. Most likely cause
            2. Recommended steps
            3. Escalation note if needed
            """
        )

        return SupportPromptAssembly(
            systemInstructions: systemInstructions,
            userPrompt: sections.joined(separator: "\n\n")
        )
    }

    private func recentConversationBlock(from messages: [SupportChatMessage]) -> String? {
        let history = messages.suffix(6)
        guard !history.isEmpty else { return nil }

        let lines = history.map { message in
            "\(message.role.title): \(message.text)"
        }
        return """
        [RECENT CONVERSATION]
        \(lines.joined(separator: "\n"))
        """
    }

    private func userContextBlock(_ context: SupportUserContext?) -> String {
        guard let context else {
            return "[USER CONTEXT]\nUser context is unavailable."
        }

        return """
        [USER CONTEXT]
        Source tool: \(context.toolName)
        Payload:
        \(context.prettyPrinted)
        """
    }

    private func ticketContextBlock(_ context: SupportTicketContext?) -> String {
        guard let context else {
            return "[TICKET CONTEXT]\nTicket context is unavailable."
        }

        return """
        [TICKET CONTEXT]
        Source tool: \(context.toolName)
        Payload:
        \(context.prettyPrinted)
        """
    }

    private func consistencyBlock(_ ticketMatchesUser: Bool?) -> String {
        let text: String
        if let ticketMatchesUser {
            if ticketMatchesUser {
                text = "The ticket belongs to the requested user."
            } else {
                text = "The ticket does not belong to the requested user."
            }
        } else {
            text = "Ticket ownership consistency could not be verified."
        }

        return """
        [CONSISTENCY CHECK]
        \(text)
        """
    }
}
