library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
use IEEE.NUMERIC_STD.ALL;

entity fluxdot_zipper_4lane is
    Generic (
        -- Instelbare maximale pauzeduur in klokslagen (bijv. 1000 op chip, 4 in simulatie)
        TIMEOUT_CYCLES : integer := 4
    );
    Port (
        clk           : in  STD_LOGIC;
        rst           : in  STD_LOGIC;
        pause_in      : in  STD_LOGIC; -- Flow Control ([PAUSE] van CPU)
        
        -- 4 parallelle sporen (10 bits per dot):
        -- Bit 9 = BAD_DOT ('1' = defect/versleten -> negeren)
        -- Bit 8 = ACTIVE  ('1' = actief, '0' = slapend)
        -- Bit 7..0 = Data Byte
        lane0_in      : in  STD_LOGIC_VECTOR(9 downto 0);
        lane1_in      : in  STD_LOGIC_VECTOR(9 downto 0);
        lane2_in      : in  STD_LOGIC_VECTOR(9 downto 0);
        lane3_in      : in  STD_LOGIC_VECTOR(9 downto 0);
        
        -- Aaneengeritste uitgang + Onafhankelijke Status & Timer-uitgangen
        zipped_data   : out STD_LOGIC_VECTOR(31 downto 0);
        valid_bytes   : out STD_LOGIC_VECTOR(2 downto 0);
        skid_active   : out STD_LOGIC; -- '1' als remweg-buffer bezet is
        overflow_err  : out STD_LOGIC; -- '1' als Skid-Buffer overloopt
        timeout_err   : out STD_LOGIC; -- '1' als processor te lang op [PAUSE] hangt
        fault_out     : out STD_LOGIC  -- Samengevatte foutlijn (Standalone IRQ of Trident trigger)
    );
end fluxdot_zipper_4lane;

architecture RTL of fluxdot_zipper_4lane is
    signal effective_mask : STD_LOGIC_VECTOR(3 downto 0);
    signal d0, d1, d2, d3 : STD_LOGIC_VECTOR(7 downto 0);
    
    -- Combinatorische rits-signalen
    signal comb_data      : STD_LOGIC_VECTOR(31 downto 0);
    signal comb_valid     : STD_LOGIC_VECTOR(2 downto 0);
    
    -- Skid-Buffer (Remweg-vangnet)
    signal skid_data      : STD_LOGIC_VECTOR(31 downto 0);
    signal skid_valid     : STD_LOGIC_VECTOR(2 downto 0);
    signal skid_full      : STD_LOGIC;
    
    -- Watchdog Timer & Foutregisters
    signal pause_timer    : integer range 0 to TIMEOUT_CYCLES + 1 := 0;
    signal out_data_reg   : STD_LOGIC_VECTOR(31 downto 0);
    signal out_valid_reg  : STD_LOGIC_VECTOR(2 downto 0);
    signal ovf_err_reg    : STD_LOGIC;
    signal tmo_err_reg    : STD_LOGIC;
begin

    -- Filter slapende (Bit 8 = '0') én versleten (Bit 9 = '1') dots direct uit
    effective_mask(3) <= lane0_in(8) and (not lane0_in(9));
    effective_mask(2) <= lane1_in(8) and (not lane1_in(9));
    effective_mask(1) <= lane2_in(8) and (not lane2_in(9));
    effective_mask(0) <= lane3_in(8) and (not lane3_in(9));

    d0 <= lane0_in(7 downto 0);
    d1 <= lane1_in(7 downto 0);
    d2 <= lane2_in(7 downto 0);
    d3 <= lane3_in(7 downto 0);

    -- Stap 1: Single-cycle Barrel Shifter (Rits-logica)
    process(effective_mask, d0, d1, d2, d3)
    begin
        case effective_mask is
            when "0000" => comb_data <= x"00000000";          comb_valid <= "000";
            when "1000" => comb_data <= d0 & x"000000";       comb_valid <= "001";
            when "0100" => comb_data <= d1 & x"000000";       comb_valid <= "001";
            when "0010" => comb_data <= d2 & x"000000";       comb_valid <= "001";
            when "0001" => comb_data <= d3 & x"000000";       comb_valid <= "001";
            when "1100" => comb_data <= d0 & d1 & x"0000";    comb_valid <= "010";
            when "1010" => comb_data <= d0 & d2 & x"0000";    comb_valid <= "010";
            when "1001" => comb_data <= d0 & d3 & x"0000";    comb_valid <= "010";
            when "0110" => comb_data <= d1 & d2 & x"0000";    comb_valid <= "010";
            when "0101" => comb_data <= d1 & d3 & x"0000";    comb_valid <= "010";
            when "0011" => comb_data <= d2 & d3 & x"0000";    comb_valid <= "010";
            when "1110" => comb_data <= d0 & d1 & d2 & x"00"; comb_valid <= "011";
            when "1101" => comb_data <= d0 & d1 & d3 & x"00"; comb_valid <= "011";
            when "1011" => comb_data <= d0 & d2 & d3 & x"00"; comb_valid <= "011";
            when "0111" => comb_data <= d1 & d2 & d3 & x"00"; comb_valid <= "011";
            when "1111" => comb_data <= d0 & d1 & d2 & d3;    comb_valid <= "100";
            when others => comb_data <= x"00000000";          comb_valid <= "000";
        end case;
    end process;

    -- Stap 2: Skid-Buffer, Watchdog Timer & Foutdetectie
    process(clk)
    begin
        if rising_edge(clk) then
            if rst = '1' then
                out_data_reg  <= (others => '0');
                out_valid_reg <= "000";
                skid_data     <= (others => '0');
                skid_valid    <= "000";
                skid_full     <= '0';
                pause_timer   <= 0;
                ovf_err_reg   <= '0';
                tmo_err_reg   <= '0';
            else
                if pause_in = '0' then
                    -- CPU is weer wakker: reset de Watchdog Timer!
                    pause_timer <= 0;
                    
                    -- Leeg eerst eventuele remweg-buffer
                    if skid_full = '1' then
                        out_data_reg  <= skid_data;
                        out_valid_reg <= skid_valid;
                        if comb_valid /= "000" then
                            skid_data  <= comb_data;
                            skid_valid <= comb_valid;
                            skid_full  <= '1';
                        else
                            skid_full  <= '0';
                        end if;
                    else
                        out_data_reg  <= comb_data;
                        out_valid_reg <= comb_valid;
                    end if;
                else
                    -- CPU staat op [PAUSE] ('1'): start/verhoog de Watchdog Timer!
                    if pause_timer < TIMEOUT_CYCLES then
                        pause_timer <= pause_timer + 1;
                    else
                        -- Processor hangt te lang vast -> sla alarm!
                        tmo_err_reg <= '1';
                    end if;

                    -- Vang eventuele remweg-data veilig op in de Skid-Buffer
                    if comb_valid /= "000" then
                        if skid_full = '0' then
                            skid_data  <= comb_data;
                            skid_valid <= comb_valid;
                            skid_full  <= '1';
                        else
                            ovf_err_reg <= '1';
                        end if;
                    end if;
                end if;
            end if;
        end if;
    end process;

    zipped_data  <= out_data_reg;
    valid_bytes  <= out_valid_reg;
    skid_active  <= skid_full;
    overflow_err <= ovf_err_reg;
    timeout_err  <= tmo_err_reg;
    fault_out    <= ovf_err_reg or tmo_err_reg;

end RTL;
