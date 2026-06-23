#!/bin/bash
set -e

CSV_FILE="config/confluence.csv"

# Validate environment variables (Adding PARENT_PAGE_ID check)
if [ -z "$CONFLUENCE_DOMAIN" ] || [ -z "$CONFLUENCE_EMAIL" ] || [ -z "$CONFLUENCE_API_TOKEN" ] || [ -z "$PARENT_PAGE_ID" ]; then
    echo "Error: Missing required Confluence environment variables (including PARENT_PAGE_ID)."
    exit 1
fi

if [ ! -f "$CSV_FILE" ]; then
    echo "Error: $CSV_FILE not found."
    exit 1
fi

echo "Reading pages from $CSV_FILE..."
echo "Creating them as child pages under Parent ID: $PARENT_PAGE_ID"

# Base64 encode credentials for Basic Auth header
AUTH_HEADER=$(echo -n "$CONFLUENCE_EMAIL:$CONFLUENCE_API_TOKEN" | base64 | tr -d '\n\r')
URL="https://$CONFLUENCE_DOMAIN/wiki/api/v2/pages"

count=0

# Preprocess CSV to strip Windows carriage returns globally
sed 's/\r//g' "$CSV_FILE" | tail -n +2 | while IFS=',' read -r space_id title content || [ -n "$space_id" ]; do
    
    if [ "$count" -ge 2 ]; then
        echo "Reached the limit of 2 pages. Stopping."
        break
    fi

    # Clean up trailing/leading whitespace
    space_id=$(echo "$space_id" | xargs)
    title=$(echo "$title" | xargs)
    content=$(echo "$content" | xargs)

    # Skip empty lines
    if [ -z "$space_id" ] && [ -z "$title" ]; then
        continue
    fi

    echo "Processing page $((count+1)): $title"

    # FIX: Included parentId into the root of the JSON payload
    PAYLOAD=$(jq -n \
      --arg space "$space_id" \
      --arg parent "$PARENT_PAGE_ID" \
      --arg ttitle "$title" \
      --arg bodycontent "$content" \
      '{
        spaceId: $space,
        parentId: $parent,
        status: "current",
        title: $ttitle,
        body: {
          representation: "storage",
          value: $bodycontent
        }
      }')

    # Send POST request to Confluence REST API v2
    RESPONSE=$(curl -s -w "\n%{http_code}" \
      -X POST \
      -H "Authorization: Basic $AUTH_HEADER" \
      -H "Content-Type: application/json" \
      -H "Accept: application/json" \
      -d "$PAYLOAD" \
      "$URL")

    # Separate response body from HTTP Status Code
    HTTP_STATUS=$(echo "$RESPONSE" | tail -n1)
    RESPONSE_BODY=$(echo "$RESPONSE" | sed '$d')

    if [ "$HTTP_STATUS" -eq 200 ] || [ "$HTTP_STATUS" -eq 201 ]; then
        PAGE_ID=$(echo "$RESPONSE_BODY" | jq -r '.id')
        echo "Successfully created child page ID: $PAGE_ID"
    else
        echo "Failed to create page. HTTP Status: $HTTP_STATUS"
        echo "Response: $RESPONSE_BODY"
    fi

    count=$((count+1))
done