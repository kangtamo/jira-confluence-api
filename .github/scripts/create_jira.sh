#!/bin/bash
set -e
 
CSV_FILE="config/jira.csv"
 
if [ -z "$JIRA_DOMAIN" ] || [ -z "$JIRA_EMAIL" ] || [ -z "$JIRA_API_TOKEN" ]; then
    echo "Error: Missing required JIRA environment variables."
    exit 1
fi
 
if [ ! -f "$CSV_FILE" ]; then
    echo "Error: $CSV_FILE not found."
    exit 1
fi
 
# FIX: Use 'base64 -w 0' (or pass through tr to strip any newlines from the auth string)
AUTH_HEADER=$(echo -n "$JIRA_EMAIL:$JIRA_API_TOKEN" | base64 | tr -d '\n\r')
URL="https://$JIRA_DOMAIN/rest/api/3/issue"
 
count=0
 
# FIX: Read the file while explicitly stripping Windows carriage returns (\r) globally up front
sed 's/\r//g' "$CSV_FILE" | tail -n +2 | while IFS=',' read -r project summary description type || [ -n "$project" ]; do
    if [ "$count" -ge 2 ]; then
        echo "Reached the limit of 2 issues. Stopping."
        break
    fi
 
    # Clean up any leftover padding whitespace from the fields
    project=$(echo "$project" | xargs)
    summary=$(echo "$summary" | xargs)
    description=$(echo "$description" | xargs)
    type=$(echo "$type" | xargs)
 
    # Skip empty lines
    if [ -z "$project" ] && [ -z "$summary" ]; then
        continue
    fi
 
    echo "Processing issue $((count+1)): $summary"
 
    PAYLOAD=$(jq -n \
      --arg proj "$project" \
      --arg sum "$summary" \
      --arg desc "$description" \
      --arg itype "$type" \
      '{
        fields: {
          project: { key: $proj },
          summary: $sum,
          description: {
            type: "doc",
            version: 1,
            content: [
              {
                type: "paragraph",
                content: [
                  {
                    type: "text",
                    text: $desc
                  }
                ]
              }
            ]
          },
          issuetype: { name: $itype }
        }
      }')
 
    RESPONSE=$(curl -s -w "\n%{http_code}" \
      -X POST \
      -H "Authorization: Basic $AUTH_HEADER" \
      -H "Content-Type: application/json" \
      -H "Accept: application/json" \
      -d "$PAYLOAD" \
      "$URL")
 
    HTTP_STATUS=$(echo "$RESPONSE" | tail -n1)
    RESPONSE_BODY=$(echo "$RESPONSE" | sed '$d')
 
    if [ "$HTTP_STATUS" -eq 201 ]; then
        ISSUE_KEY=$(echo "$RESPONSE_BODY" | jq -r '.key')
        echo "Successfully created issue: $ISSUE_KEY"
    else
        echo "Failed to create issue. HTTP Status: $HTTP_STATUS"
        echo "Response: $RESPONSE_BODY"
    fi
 
    count=$((count+1))
done
 