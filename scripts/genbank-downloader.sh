ASSEMBLY_URL="https://ftp.ncbi.nlm.nih.gov/genomes/ASSEMBLY_REPORTS/assembly_summary_genbank.txt"
ASSEMBLY_FILE="assembly_summary_genbank.txt"

VERBOSE=false
DOWNLOAD_FILES=false
OUTPUT_FORMAT="20"

FILTER_AC=""
FILTER_BP=""
FILTER_BS=""
FILTER_TAXID=""
FILTER_ORGANISM=""
FILTER_AL=""
SEQ_TYPE=""
FILE_TYPE=""
FILE_SUFFIX=""

log_verbose() {
    if [[ "$VERBOSE" == true ]]; then
        echo "[INFO] $1" >&2
    fi
}

show_help() {
    cat << 'EOF'
genbank-downloader - Download e análise de dados genômicos do NCBI GenBank

USAGE:
    ./script_victor_apolonio.sh [OPTIONS]

OPTIONS:
    -h, --help              Show this help message
    -v, --verbose           Enable verbose output
    -down, --download       Download found files

SEARCH FILTERS:
    -ac <name>              Filter by assembly accession
    -bp <name>              Filter by bioproject  
    -bs <name>              Filter by biosample
    -taxid <id>             Filter by taxonomy ID
    -organism <name>        Filter by organism name
    -al <level>             Filter by assembly level
                            (Complete Genome, Chromosome, Scaffold, Contig)

OUTPUT:
    -outfmt <format>        Output columns (e.g. "1,2,8,20")
                            Default: "20" (ftp_path only)

FILE FILTERS:
    -seq-type <type>        Sequence type: aa (amino acid) or nt (nucleotide)
    -file-type <type>       File type: all, fna, gbff, faa, gff
    -file-suffix <suffix>   File suffix (e.g. _genomic.fna.gz)

EXAMPLES:
    ./script_victor_apolonio.sh -h
    ./script_victor_apolonio.sh -v -organism Azospirillum
    ./script_victor_apolonio.sh -organism Escherichia -outfmt "1,8,20"
    ./script_victor_apolonio.sh -taxid 511145 --download

EOF
}

download_assembly_summary() {
    log_verbose "Verificando se o arquivo assembly_summary_genbank.txt existe..."
    
    if [[ ! -f "$ASSEMBLY_FILE" ]]; then
        log_verbose "Arquivo não encontrado. Fazendo download de $ASSEMBLY_URL"
        echo "Baixando assembly_summary_genbank.txt..."
        
        if wget -q "$ASSEMBLY_URL" -O "$ASSEMBLY_FILE"; then
            log_verbose "Download concluído com sucesso!"
        else
            echo "ERRO: Falha no download do arquivo assembly_summary_genbank.txt" >&2
            exit 1
        fi
    else
        log_verbose "Arquivo assembly_summary_genbank.txt já existe localmente."
    fi
}

apply_filters() {
    local temp_file=$(mktemp)
    local input_file="$1"
    
    # Copia o arquivo original
    cp "$input_file" "$temp_file"
    
    # Aplica filtros sequencialmente
    if [[ -n "$FILTER_AC" ]]; then
        log_verbose "Aplicando filtro assembly_accession: $FILTER_AC"
        grep -i "$FILTER_AC" "$temp_file" > "${temp_file}.tmp" && mv "${temp_file}.tmp" "$temp_file"
    fi
    
    if [[ -n "$FILTER_BP" ]]; then
        log_verbose "Aplicando filtro bioproject: $FILTER_BP"
        awk -F'\t' -v filter="$FILTER_BP" 'tolower($2) ~ tolower(filter)' "$temp_file" > "${temp_file}.tmp" && mv "${temp_file}.tmp" "$temp_file"
    fi
    
    if [[ -n "$FILTER_BS" ]]; then
        log_verbose "Aplicando filtro biosample: $FILTER_BS"
        awk -F'\t' -v filter="$FILTER_BS" 'tolower($3) ~ tolower(filter)' "$temp_file" > "${temp_file}.tmp" && mv "${temp_file}.tmp" "$temp_file"
    fi
    
    if [[ -n "$FILTER_TAXID" ]]; then
        log_verbose "Aplicando filtro taxonomy ID: $FILTER_TAXID"
        awk -F'\t' -v filter="$FILTER_TAXID" '$6 == filter' "$temp_file" > "${temp_file}.tmp" && mv "${temp_file}.tmp" "$temp_file"
    fi
    
    if [[ -n "$FILTER_ORGANISM" ]]; then
        log_verbose "Aplicando filtro organismo: $FILTER_ORGANISM"
        awk -F'\t' -v filter="$FILTER_ORGANISM" 'tolower($8) ~ tolower(filter)' "$temp_file" > "${temp_file}.tmp" && mv "${temp_file}.tmp" "$temp_file"
    fi
    
    if [[ -n "$FILTER_AL" ]]; then
        log_verbose "Aplicando filtro assembly level: $FILTER_AL"
        awk -F'\t' -v filter="$FILTER_AL" 'tolower($12) ~ tolower(filter)' "$temp_file" > "${temp_file}.tmp" && mv "${temp_file}.tmp" "$temp_file"
    fi
    
    echo "$temp_file"
}

format_output() {
    local input_file="$1"
    local format="$OUTPUT_FORMAT"
    
    log_verbose "Formatando saída com colunas: $format"
    
    # Converte string de colunas em array
    IFS=',' read -ra COLUMNS <<< "$format"
    
    # Constrói comando awk dinamicamente
    local awk_cmd='BEGIN{OFS="\t"} {'
    local first=true
    for col in "${COLUMNS[@]}"; do
        col=$(echo "$col" | tr -d ' ')
        if [[ "$first" == true ]]; then
            awk_cmd+="printf \$${col}"
            first=false
        else
            awk_cmd+="; printf \"\t\" \$${col}"
        fi
    done
    awk_cmd+='; print ""}'
    
    awk -F'\t' "$awk_cmd" "$input_file"
}

build_download_url() {
    local base_path="$1"
    
    # Remove protocolos se presentes
    base_path=${base_path#ftp://}
    base_path=${base_path#https://}
    
    # Extrai o nome base do assembly (última parte do path)
    local assembly_name=$(basename "$base_path")
    
    # Usa HTTPS como padrão
    local base_url="https://${base_path}"
    
    # Determina o arquivo a baixar
    local filename=""
    
    if [[ -n "$FILE_SUFFIX" ]]; then
        filename="${assembly_name}${FILE_SUFFIX}"
    elif [[ -n "$FILE_TYPE" ]]; then
        case "$FILE_TYPE" in
            "fna")
                if [[ "$SEQ_TYPE" == "nt" || -z "$SEQ_TYPE" ]]; then
                    filename="${assembly_name}_genomic.fna.gz"
                fi
                ;;
            "gbff")
                filename="${assembly_name}_genomic.gbff.gz"
                ;;
            "faa")
                if [[ "$SEQ_TYPE" == "aa" || -z "$SEQ_TYPE" ]]; then
                    filename="${assembly_name}_protein.faa.gz"
                fi
                ;;
            "gff")
                filename="${assembly_name}_genomic.gff.gz"
                ;;
            "all")
                # Para 'all', lista todos os arquivos disponíveis
                filename="${assembly_name}_genomic.fna.gz"
                ;;
        esac
    else
        # Default: arquivo genomic.fna.gz
        filename="${assembly_name}_genomic.fna.gz"
    fi
    
    if [[ -n "$filename" ]]; then
        echo "${base_url}/${filename}"
    else
        echo "$base_url"
    fi
}

perform_downloads() {
    local input_file="$1"
    local download_dir="downloads"
    
    log_verbose "Iniciando downloads..."
    
    # Cria diretório de downloads
    mkdir -p "$download_dir"
    
    local count=0
    local total=0
    
    while IFS=$'\t' read -r line; do
        # Pula linhas vazias ou cabeçalho
        if [[ -z "$line" || "$line" =~ ^#.*$ ]]; then
            continue
        fi
        
        # Extrai o ftp_path (última coluna)
        local ftp_path=$(echo "$line" | awk -F'\t' '{print $NF}')
        
        # Verifica se é uma URL válida (HTTPS ou FTP)
        if [[ -n "$ftp_path" && ("$ftp_path" =~ ^https:// || "$ftp_path" =~ ^ftp://) ]]; then
            local download_url=$(build_download_url "$ftp_path")
            local filename=$(basename "$download_url")
            
            ((total++))
            
            log_verbose "Tentando baixar: $filename"
            echo "Baixando $filename..."
            
            # Verifica se o arquivo existe antes de tentar baixar
            if wget --spider -q "$download_url" 2>/dev/null; then
                if wget -q "$download_url" -O "$download_dir/$filename"; then
                    log_verbose "Sucesso: $filename"
                    ((count++))
                else
                    echo "AVISO: Falha no download de $filename" >&2
                fi
            else
                echo "AVISO: Arquivo $filename não encontrado no servidor" >&2
            fi
        fi
    done < "$input_file"
    
    echo "Downloads concluídos: $count de $total arquivo(s) baixado(s) em $download_dir/"
}

main() {
    while [[ $# -gt 0 ]]; do
        case $1 in
            -h|/h|-help|/help|--help)
                show_help
                exit 0
                ;;
            -v)
                VERBOSE=true
                shift
                ;;
            -down|--download)
                DOWNLOAD_FILES=true
                shift
                ;;
            -ac)
                FILTER_AC="$2"
                shift 2
                ;;
            -bp)
                FILTER_BP="$2"
                shift 2
                ;;
            -bs)
                FILTER_BS="$2"
                shift 2
                ;;
            -taxid)
                FILTER_TAXID="$2"
                shift 2
                ;;
            -organism)
                FILTER_ORGANISM="$2"
                shift 2
                ;;
            -al)
                FILTER_AL="$2"
                shift 2
                ;;
            -outfmt)
                OUTPUT_FORMAT="$2"
                shift 2
                ;;
            -seq-type)
                SEQ_TYPE="$2"
                shift 2
                ;;
            -file-type)
                FILE_TYPE="$2"
                shift 2
                ;;
            -file-suffix)
                FILE_SUFFIX="$2"
                shift 2
                ;;
            *)
                echo "ERRO: Opção desconhecida: $1" >&2
                echo "Use -h para ver a ajuda." >&2
                exit 1
                ;;
        esac
    done

    download_assembly_summary

    log_verbose "Aplicando filtros ao arquivo..."
    filtered_file=$(apply_filters "$ASSEMBLY_FILE")

    result_count=$(wc -l < "$filtered_file")
    log_verbose "Encontrados $result_count resultado(s)"
    
    if [[ $result_count -eq 0 ]]; then
        echo "Nenhum resultado encontrado com os filtros especificados."
        rm -f "$filtered_file"
        exit 0
    fi

    log_verbose "Formatando saída..."
    formatted_output=$(mktemp)
    format_output "$filtered_file" > "$formatted_output"
    
    cat "$formatted_output"

    if [[ "$DOWNLOAD_FILES" == true ]]; then
        perform_downloads "$formatted_output"
    else
        log_verbose "Downloads não solicitados (use -down para baixar arquivos)"
    fi

    rm -f "$filtered_file" "$formatted_output"
    
    log_verbose "Processamento concluído!"
    
}

main "$@"