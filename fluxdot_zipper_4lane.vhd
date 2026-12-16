library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
use IEEE.NUMERIC_STD.ALL;

entity fluxdot_zipper_4lane is
    Port (
        clk           : in  STD_LOGIC;
        rst           : in  STD_LOGIC;
        pause_in      : in  STD_LOGIC; -- Flow Control ([PAUSE] van CPU/Trident)
        
        -- 4 parallelle sporen: Bit 8 = Active-vlag ('1'=actief, '0'=slapend), Bit 7..0 = Data Byte
        lane0_in      : in  STD_LOGIC_VECTOR(8 downto 0);
        lane1_in      : in  STD_LOGIC_VECTOR(8 downto 0);
        lane2_in      : in  STD_LOGIC_VECTOR(8 downto 0);
        lane3_in      : in  STD_LOGIC_VECTOR(8 downto 0);
        
        -- Aaneengeritste uitgang (maximaal 4 Bytes strak achter elkaar zonder gaten)
        zipped_data   : out STD_LOGIC_VECTOR(31 downto 0);
        valid_bytes   : out STD_LOGIC_VECTOR(2 downto 0)  -- Aantal geldige bytes (0 t/m 4)
    );
end fluxdot_zipper_4lane;

architecture RTL of fluxdot_zipper_4lane is
    signal active_mask : STD_LOGIC_VECTOR(3 downto 0);
    signal d0, d1, d2, d3 : STD_LOGIC_VECTOR(7 downto 0);
begin

    -- Verzamel de 4 Active-vlaggen en koppel de databits los
    active_mask <= lane0_in(8) & lane1_in(8) & lane2_in(8) & lane3_in(8);
    d0 <= lane0_in(7 downto 0);
    d1 <= lane1_in(7 downto 0);
    d2 <= lane2_in(7 downto 0);
    d3 <= lane3_in(7 downto 0);

    -- Synchrone Barrel Shifter (Rits-logica) met Flow Control
    process(clk)
    begin
        if rising_edge(clk) then
            if rst = '1' then
                zipped_data <= (others => '0');
                valid_bytes <= "000";
            elsif pause_in = '0' then  -- Alleen ritsen als CPU niet op [PAUSE] staat
                case active_mask is
                    -- 0 actieve dots
                    when "0000" =>
                        zipped_data <= x"00000000";
                        valid_bytes <= "000"; -- 0 bytes
                        
                    -- 1 actieve dot (wordt altijd naar voorste plek 31..24 geschoven)
                    when "1000" =>
                        zipped_data <= d0 & x"000000";
                        valid_bytes <= "001";
                    when "0100" =>
                        zipped_data <= d1 & x"000000";
                        valid_bytes <= "001";
                    when "0010" =>
                        zipped_data <= d2 & x"000000";
                        valid_bytes <= "001";
                    when "0001" =>
                        zipped_data <= d3 & x"000000";
                        valid_bytes <= "001";

                    -- 2 actieve dots (strak tegen elkaar aan geschoven naar 31..16)
                    when "1100" =>
                        zipped_data <= d0 & d1 & x"0000";
                        valid_bytes <= "010";
                    when "1010" =>
                        zipped_data <= d0 & d2 & x"0000";
                        valid_bytes <= "010";
                    when "1001" =>
                        zipped_data <= d0 & d3 & x"0000";
                        valid_bytes <= "010";
                    when "0110" =>
                        zipped_data <= d1 & d2 & x"0000";
                        valid_bytes <= "010";
                    when "0101" =>
                        zipped_data <= d1 & d3 & x"0000";
                        valid_bytes <= "010";
                    when "0011" =>
                        zipped_data <= d2 & d3 & x"0000";
                        valid_bytes <= "010";

                    -- 3 actieve dots (slapende dot ertussenuit geknipt -> 31..8)
                    when "1110" =>
                        zipped_data <= d0 & d1 & d2 & x"00";
                        valid_bytes <= "011";
                    when "1101" =>
                        zipped_data <= d0 & d1 & d3 & x"00";
                        valid_bytes <= "011";
                    when "1011" =>
                        zipped_data <= d0 & d2 & d3 & x"00";
                        valid_bytes <= "011";
                    when "0111" =>
                        zipped_data <= d1 & d2 & d3 & x"00";
                        valid_bytes <= "011";

                    -- Alle 4 dots actief (100% doorvoer zonder verschuiving)
                    when "1111" =>
                        zipped_data <= d0 & d1 & d2 & d3;
                        valid_bytes <= "100"; -- 4 bytes

                    when others =>
                        zipped_data <= (others => '0');
                        valid_bytes <= "000";
                end case;
            end if;
            -- Als pause_in = '1', blijven zipped_data en valid_bytes exact bevroren staan!
        end if;
    end process;

end RTL;
